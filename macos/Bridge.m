// One-way events into the Blood UI loop. AppKit and the worker completion
// callback deliver on the main thread, so no borrowed Blood buffers escape.
#import <AppKit/AppKit.h>
#import <stdint.h>
#include <string.h>
#include <errno.h>
#include <fcntl.h>
#include <unistd.h>

void BCInstallDrop(void);
void BCCompact(void);
void BCHide(void);
void BCUpdateDrop(NSArray<NSString *> *, NSInteger, BOOL, BOOL);
NSArray<NSString *> *BCPaste(BOOL);
void BCSetCollect(BOOL);
void BCCleanupClipboardFiles(void);
BOOL BCCopy(NSArray<NSString *> *);
BOOL BCReplaceIfUnchanged(NSArray<NSString *> *, NSArray<NSString *> *);
BOOL BCStart(NSString *, NSArray<NSString *> *, NSString *, BOOL, NSString *, NSUInteger);
void BCCancel(void);

static NSMutableArray<NSData *> *events;
static BOOL collecting;
static BOOL copyBack;
static NSUInteger currentJob;
static NSArray *currentPaths;

// Main-thread-only. One byte denotes a nonempty queue, regardless of burst
// size. Blood watches the read end using AppKit's one-shot dispatch source.
static int wakeRead = -1, wakeWrite = -1;
static BOOL waiting;
static void signalEvents(void) {
    if (wakeWrite >= 0) {
        while (write(wakeWrite, "!", 1) == -1 && errno == EINTR) {}
    }
    if (waiting) CFRunLoopStop(CFRunLoopGetMain());
}

int32_t bc_events_fd(void) {
    if (wakeRead >= 0) return wakeRead;
    int fds[2];
    if (pipe(fds) < 0) return -1;
    for (int i=0; i<2; ++i) {
        if (fcntl(fds[i], F_SETFD, FD_CLOEXEC) < 0 ||
            fcntl(fds[i], F_SETFL, O_NONBLOCK) < 0) {
            close(fds[0]); close(fds[1]);
            return -1;
        }
    }
    wakeRead = fds[0];
    wakeWrite = fds[1];
    if (events.count) signalEvents();
    return wakeRead;
}

void bc_close_events(void) {
    if (wakeWrite >= 0) close(wakeWrite);
    if (wakeRead >= 0) close(wakeRead);
    wakeRead = wakeWrite = -1;
}

void bc_mounted(void) {
    @autoreleasepool { BCInstallDrop(); }
}

static NSString *shortName(NSString *name) {
    if (name.length <= 24) return name;
    NSRange a = [name rangeOfComposedCharacterSequencesForRange:NSMakeRange(0, 15)];
    NSRange b = [name rangeOfComposedCharacterSequencesForRange:NSMakeRange(name.length-7, 7)];
    return [NSString stringWithFormat:@"%@…%@",[name substringWithRange:a],[name substringWithRange:b]];
}
static void post(NSString *kind, NSUInteger job, NSArray *items, NSString *note) {
    if (!events) events = [NSMutableArray new];
    NSData *data = [NSJSONSerialization dataWithJSONObject:@{
        @"kind":kind, @"job":@(job), @"items":items, @"note":note
    } options:0 error:nil];
    if (data) {
        [events addObject:data];
        if (events.count == 1) signalEvents();
    }
}
// Only the row ID crosses the event queue. The pixels use a bounded binary transfer.
void BCThumbnailReady(uint64_t rowID) { post(@"thumbnail",rowID,@[],@""); }

static NSDictionary *entry(NSString *path, NSString *result, NSNumber *bytes, NSString *detail) {
    return @{@"path":path, @"title":shortName(path.lastPathComponent),
             @"result":result, @"before":@0, @"bytes":bytes, @"detail":detail};
}
static void incoming(NSArray *paths, BOOL background) {
    static NSSet *extensions;
    if (!extensions) extensions = [NSSet setWithArray:[@"png jpg jpeg heic heif webp avif tif tiff bmp gif mov mp4 m4v pdf m4a mp3 wav flac aiff aif aac caf svg webm mkv" componentsSeparatedByString:@" "]];
    NSMutableArray *items = [NSMutableArray new];
    for (NSString *path in paths) {
        if (path.isAbsolutePath && [extensions containsObject:path.pathExtension.lowercaseString]) {
            [items addObject:entry(path, @"", @0, @"")];
        }
    }
    if (items.count > 64) {
        post(@"notice",0,@[],@"Choose up to 64 files.");
    } else if (items.count) {
        post(background ? @"collected" : @"added",0,items,
            items.count == paths.count ? @"" : @"Unsupported files skipped");
    } else if (!background) {
        post(@"notice",0,@[],@"Choose images, video, audio or PDFs.");
    }
}

void BCReceiveFiles(NSArray<NSString *> *paths) { incoming(paths, NO); }
void BCShared(NSArray<NSString *> *paths) {
    NSMutableArray *done = [NSMutableArray new];
    for (NSString *p in paths) [done addObject:entry(p,@"",@0,@"")];
    post(@"shared",0,done,@"Dropped · check the draft");
}

void BCFinished(NSUInteger job, NSDictionary *report) {
    if (!currentJob || job != currentJob) return;
    currentJob = 0;
    NSArray *sources = currentPaths;
    currentPaths = nil;
    if (![report[@"ok"] boolValue]) {
        NSString *failure = report[@"error"];
        for (NSDictionary *file in report[@"files"]) {
            NSString *reason = file[@"error"];
            if (![reason isKindOfClass:NSString.class] || !reason.length) continue;
            failure = reason;
            if ([reason containsString:@"risk"]) break;
        }
        if (failure.length > 100) failure = [failure substringToIndex:100];
        post(@"failed",job,@[],failure.length ? failure : @"Couldn’t fit batch · raise the limit or retry");
        return;
    }
    NSMutableArray *rows = [NSMutableArray new];
    NSMutableArray *outputs = [NSMutableArray new];
    BOOL smaller = YES;
    NSString *warning = nil;
    for (NSDictionary *file in report[@"files"]) {
        NSString *path = file[@"input"];
        NSString *out = [file[@"output"] isKindOfClass:NSString.class] ? file[@"output"] : path;
        NSNumber *before = file[@"before"];
        NSNumber *after = file[@"after"];
        if ([after compare:before] != NSOrderedAscending || [out isEqual:path]) smaller = NO;
        NSString *info = [file[@"info"] isKindOfClass:NSString.class] ? file[@"info"] : @"";
        NSString *detail = @"";
        if ([info hasPrefix:@"Detail risk"]) {
            NSArray *parts = [info componentsSeparatedByString:@" · "];
            detail = parts.count > 1 ? [NSString stringWithFormat:@"%@ · %@",parts[0],parts[1]] : info;
            warning = detail;
        } else {
            NSRange sample = [info rangeOfString:@"Sample "];
            if (sample.location != NSNotFound) detail = [info substringFromIndex:sample.location];
            if ([info containsString:@"Check detail"]) {
                if (!warning) warning = @"Check detail before sharing";
                if (!detail.length) detail = @"Check detail";
            }
        }
        NSMutableDictionary *value = [entry(path,out,after,detail) mutableCopy];
        value[@"before"] = before;
        [rows addObject:value];
        [outputs addObject:out];
    }
    BOOL replaced = !warning && copyBack && smaller && BCReplaceIfUnchanged(sources,outputs);
    post(@"done",job,rows,warning ?: (replaced ? @"Copied smaller result" : @""));
}

static NSString *utf8(const uint8_t *p, uint64_t n) {
    return [[NSString alloc] initWithBytes:p length:n encoding:NSUTF8StringEncoding];
}
static NSArray *pathsFrom(const uint8_t *p, uint64_t n) {
    if (!n) return @[];
    return [utf8(p,n) componentsSeparatedByString:@"\0"];
}

int32_t bc_submit(const uint8_t *exe,uint64_t e,const uint8_t *items,uint64_t n,
                  const uint8_t *cap,uint64_t l,uint32_t each,const uint8_t *q,uint64_t m,uint64_t job) {
    @autoreleasepool {
        NSString *engine = utf8(exe,e);
        if (![engine isAbsolutePath]) {
            for (NSString *dir in [NSProcessInfo.processInfo.environment[@"PATH"] componentsSeparatedByString:@":"]) {
                NSString *candidate = [dir stringByAppendingPathComponent:engine];
                if ([NSFileManager.defaultManager isExecutableFileAtPath:candidate]) { engine=candidate; break; }
            }
        }
        NSArray *paths = pathsFrom(items,n);
        if (!BCStart(engine, paths, l ? utf8(cap,l) : @"", each != 0, utf8(q,m),job)) return 0;
        currentJob = job;
        currentPaths = paths;
        return 1;
    }
}

uint64_t bc_poll(void) {
    @autoreleasepool {
        static NSTimeInterval nextSweep;
        NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
        if (now >= nextSweep) {
            nextSweep = now + 3600;
            BCCleanupClipboardFiles();
        }
        if (collecting && !events.count) {
            NSArray *batch = BCPaste(YES);
            if (batch.count) incoming(batch,YES);
        }
        return events.firstObject.length;
    }
}
uint64_t bc_take(uint8_t *bytes, uint64_t n) {
    NSData *data = events.firstObject;
    if (!data || data.length != n) return 0;
    memcpy(bytes,data.bytes,n);
    [events removeObjectAtIndex:0];
    if (!events.count && wakeRead >= 0) {
        char token;
        while (read(wakeRead, &token, 1) == -1 && errno == EINTR) {}
    }
    return n;
}

// Do not persist clipboard opt-in or any file paths.
static NSArray<NSString *> *qualities(void) { return @[@"smart",@"lossless",@"aggressive"]; }
@interface BCMenuChoice : NSObject
@property NSInteger choice;
@end
@implementation BCMenuChoice
- (void)choose:(NSMenuItem *)sender { self.choice = sender.tag; }
@end

NSView *BCTrayView(void);

static NSPoint menuAnchor(NSRect bounds, BOOL flipped, CGFloat width, CGFloat inset, CGFloat top) {
    return NSMakePoint(MAX(NSMinX(bounds),NSMaxX(bounds)-inset-width),
                       flipped ? NSMinY(bounds)+top : NSMaxY(bounds)-top);
}

static void presentMenu(NSMenu *menu, CGFloat inset, CGFloat top) {
    NSView *view = BCTrayView();
    if (!view) return;
    if (!top) {
        // A scrolled row can start between grid lines. Use the actual click
        // in the content view for this context menu only.
        NSPoint local = [view convertPoint:view.window.mouseLocationOutsideOfEventStream fromView:nil];
        top = view.flipped ? local.y : NSHeight(view.bounds)-local.y;
    }
    NSPoint origin = menuAnchor(view.bounds,view.flipped,menu.size.width,inset,top);
    [menu popUpMenuPositioningItem:nil atLocation:origin inView:view];
}

uint32_t bc_menu(uint32_t kind, uint64_t inset, uint64_t top, uint32_t enabled) {
    @autoreleasepool {
        NSArray *labels = kind == 1 ? @[@"Show Result in Finder",@"Show Original in Finder",@"Copy Original"] :
            @[@"Select All",@"Deselect All",@"Recompress Selection",@"Show Floating Drop"];
        NSMenu *menu = [[NSMenu alloc] initWithTitle:@""];
        menu.autoenablesItems = NO;
        BCMenuChoice *target = [BCMenuChoice new];
        for (NSUInteger i=0; i<labels.count; ++i) {
            NSMenuItem *item = [menu addItemWithTitle:labels[i] action:@selector(choose:) keyEquivalent:@""];
            item.target = target;
            item.tag = i+1;
            if (i == (kind == 1 ? 0 : 2)) item.enabled = enabled != 0;
        }
        presentMenu(menu,inset,top);
        return (uint32_t)target.choice;
    }
}

void bc_save_setting(uint64_t limit, uint32_t each, const uint8_t *quality, uint64_t length) {
    @autoreleasepool {
        NSUserDefaults *settings = NSUserDefaults.standardUserDefaults;
        [settings setObject:@(limit) forKey:@"LimitBytes"];
        [settings setBool:each != 0 forKey:@"PerFile"];
        NSString *value = utf8(quality,length);
        if ([qualities() containsObject:value]) [settings setObject:value forKey:@"Quality"];
    }
}

void bc_sync_drop(const uint8_t *bytes, uint64_t n, uint64_t count, uint32_t busy, uint32_t showHandle) {
    @autoreleasepool { BCUpdateDrop(pathsFrom(bytes,n),(NSInteger)count,busy!=0,showHandle!=0); }
}

static void motionPreference(void) {
    post(@"motion",NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion,@[],@"");
}

static void appearancePreference(void) {
    NSString *mode = [NSUserDefaults.standardUserDefaults stringForKey:@"AppleInterfaceStyle"];
    post(@"appearance",[mode isEqualToString:@"Dark"],@[],@"");
}

static void restoreSettings(void) {
    appearancePreference();
    [NSDistributedNotificationCenter.defaultCenter addObserverForName:@"AppleInterfaceThemeChangedNotification"
        object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            (void)note; appearancePreference();
        }];
    motionPreference();
    [NSWorkspace.sharedWorkspace.notificationCenter
        addObserverForName:NSWorkspaceAccessibilityDisplayOptionsDidChangeNotification
        object:nil queue:NSOperationQueue.mainQueue
        usingBlock:^(NSNotification *note) { (void)note; motionPreference(); }];
    NSUserDefaults *settings = NSUserDefaults.standardUserDefaults;
    NSNumber *limit = [settings objectForKey:@"LimitBytes"];
    // Earlier builds wrote TotalMB only for explicitly selected budgets.
    // An explicit zero takes precedence over the legacy value.
    if (!limit) {
        NSInteger old = [settings integerForKey:@"TotalMB"];
        if (old > 0 && old <= 100) limit = @(old*1000000);
    }
    NSString *quality = [settings stringForKey:@"Quality"];
    if ([limit isKindOfClass:NSNumber.class] && limit.unsignedLongLongValue < 10000000000ULL)
        post(@"limit",limit.unsignedIntegerValue,@[],[settings boolForKey:@"PerFile"] ? @"each" : @"");
    if ([quality isEqual:@"small"]) quality = @"aggressive";
    if ([quality isEqual:@"high"] || [quality isEqual:@"balanced"]) quality = @"smart";
    if (quality && [qualities() containsObject:quality]) post(@"quality",0,@[],quality);
    if ([settings boolForKey:@"Manual"]) post(@"manual",0,@[],@"");
}

// Action numbers are defined in src/platform.blood.
int32_t bc_action(uint32_t action,const uint8_t *bytes,uint64_t n,uint64_t count,uint32_t flag) {
    (void)count;
    @autoreleasepool {
        switch (action) {
            case 1: BCReceiveFiles(BCPaste(NO)); break;
            case 2: return BCCopy(pathsFrom(bytes,n)) ? 1 : 0;
            case 3: BCCompact(); break;
            case 4: BCHide(); break;
            case 5: {
                NSMutableArray *paths = [NSMutableArray new];
                for (NSString *path in pathsFrom(bytes,n)) {
                    [paths addObject:path.isAbsolutePath ? path :
                        [NSFileManager.defaultManager.currentDirectoryPath stringByAppendingPathComponent:path]];
                }
                BCReceiveFiles(paths);
                break;
            }
            case 6: collecting = flag; BCSetCollect(collecting); if (!collecting) copyBack = NO; break;
            case 7: copyBack = collecting && flag; break;
            case 8: currentJob = 0; currentPaths = nil; BCCancel(); break;
            case 12: [NSUserDefaults.standardUserDefaults setBool:!flag forKey:@"Manual"]; break;
            case 13: restoreSettings(); break;
            default: return 0;
        }
        return 1;
    }
}

// Command-line mode uses the exact queue/worker path without creating a window.
// Pump the main queue for the process completion, never a busy wait.
void bc_wait(void) {
    @autoreleasepool {
        if (events.count || !currentJob) return;
        // Completion arrives on the main dispatch queue. Let it run and
        // stop this invocation from post(), without waiting out a fixed slice.
        waiting = YES;
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 3600, true);
        waiting = NO;
    }
}
