// AppKit bridge. Call on the main thread. No background queue or timer here.
// BCSetCollect(YES) starts at the current revision. Poll BCPaste(YES) while on.
// BCPaste(NO) reads immediately. BCCopy publishes a deliberate selection.
// BCReplaceIfUnchanged checks an entire capture before replacing its clipboard.
// BCIngestDrop reads the drag pasteboard without changing collection state.
// BCSetExcludedApps accepts bundle IDs or app names, including for manual reads.
// BCCleanupClipboardFiles expires private staging folders after 24 hours.
#import <AppKit/AppKit.h>
#import <sys/stat.h>
#import <time.h>
#import <unistd.h>

static NSString *const BCMarker = @"app.bloodyclipper.result";
static const NSUInteger BCMaxBytes = 64 * 1024 * 1024;
static BOOL collecting;
static NSInteger seen;
static NSArray<NSString *> *captured;
static NSArray<NSString *> *excludedApps;

#ifdef BC_CLIPBOARD_TESTS
static NSPasteboard *testBoard;
static NSURL *testRoot;
static NSString *testOwner;
static NSPasteboard *board(void) { return testBoard; }
static NSURL *captureRoot(void) { return testRoot; }
#else
static NSPasteboard *board(void) { return NSPasteboard.generalPasteboard; }
static NSURL *captureRoot(void) {
    return [NSFileManager.defaultManager.temporaryDirectory
        URLByAppendingPathComponent:@"com.entrptaher.bloodyclipper.captures" isDirectory:YES];
}
#endif

static BOOL excluded(NSPasteboard *pb) {
    if (!excludedApps.count) return NO;
    // A source marker, if present, can identify a background application.
    for (NSPasteboardItem *item in pb.pasteboardItems) {
        if (![item.types containsObject:@"org.nspasteboard.source"]) continue;
        NSString *source = [item stringForType:@"org.nspasteboard.source"];
        if (source.length) {
            for (NSString *rule in excludedApps) {
                if ([rule caseInsensitiveCompare:source] == NSOrderedSame) return YES;
            }
        }
    }
#ifdef BC_CLIPBOARD_TESTS
    NSString *identifier = testOwner;
    NSString *name = nil;
#else
    NSRunningApplication *app = NSWorkspace.sharedWorkspace.frontmostApplication;
    NSString *identifier = app.bundleIdentifier;
    NSString *name = app.localizedName;
#endif
    for (NSString *rule in excludedApps) {
        if (rule.length && ((identifier && [rule caseInsensitiveCompare:identifier] == NSOrderedSame)
            || (name && [rule caseInsensitiveCompare:name] == NSOrderedSame))) return YES;
    }
    return NO;
}

void BCSetExcludedApps(NSArray<NSString *> *rules) {
    if ([excludedApps isEqualToArray:rules]) return;
    excludedApps = [rules copy];
    captured = nil;
}

void BCSetCollect(BOOL enabled) {
    if (collecting == enabled) return;
    collecting = enabled;
    captured = nil;
    if (enabled) seen = board().changeCount;
}

static BOOL privateFolder(NSURL *url, struct stat *info) {
    return lstat(url.fileSystemRepresentation, info) == 0 && S_ISDIR(info->st_mode)
        && info->st_uid == geteuid() && !(info->st_mode & 0077);
}

static NSURL *newCapture(void) {
    NSURL *root = captureRoot();
    struct stat info;
    if (mkdir(root.fileSystemRepresentation, 0700) && errno != EEXIST) return nil;
    if (!privateFolder(root, &info)) return nil;
    NSURL *url = [root URLByAppendingPathComponent:NSUUID.UUID.UUIDString isDirectory:YES];
    return mkdir(url.fileSystemRepresentation, 0700) == 0 ? url : nil;
}

void BCCleanupClipboardFiles(void) {
    NSURL *root = captureRoot();
    struct stat info;
    if (!privateFolder(root, &info)) return;
    NSFileManager *fm = NSFileManager.defaultManager;
    time_t cutoff = time(NULL) - 24 * 60 * 60;
    for (NSURL *dir in [fm contentsOfDirectoryAtURL:root includingPropertiesForKeys:nil
                                            options:0 error:nil]) {
        if (![[NSUUID alloc] initWithUUIDString:dir.lastPathComponent]) continue;
        if (!privateFolder(dir, &info) || info.st_mtime >= cutoff) continue;
        // Only our private directory is eligible. Never follow a clipboard URL.
        [fm removeItemAtURL:dir error:nil];
    }
}

static BOOL eligible(NSString *path) {
    if (!path.isAbsolutePath) return NO;
    NSString *ext = path.pathExtension.lowercaseString;
    NSArray *formats = [@"png jpg jpeg heic heif webp avif tif tiff bmp gif mov mp4 m4v pdf m4a mp3 wav flac aiff aif aac caf svg webm mkv"
        componentsSeparatedByString:@" "];
    struct stat info;
    return [formats containsObject:ext] && stat(path.fileSystemRepresentation, &info) == 0
        && S_ISREG(info.st_mode) && info.st_size > 0;
}

static NSDictionary<NSString *, NSString *> *nativeTypes(void) {
    return @{@"png":NSPasteboardTypePNG, @"jpg":@"public.jpeg", @"heic":@"public.heic",
             @"avif":@"public.avif", @"webp":@"org.webmproject.webp",
             @"gif":@"com.compuserve.gif", @"tiff":NSPasteboardTypeTIFF, @"pdf":NSPasteboardTypePDF};
}

static NSArray<NSString *> *readItems(NSPasteboard *pb, NSInteger revision, BOOL automatic) {
    NSArray<NSPasteboardItem *> *items = pb.pasteboardItems;
    if (!items.count || items.count > 64) return @[];
    for (NSPasteboardItem *item in items) {
        for (NSString *type in item.types) {
            if ([type isEqual:@"org.nspasteboard.ConcealedType"]
                || [type isEqual:@"org.nspasteboard.TransientType"]
                || [type isEqual:@"org.nspasteboard.AutoGeneratedType"]
                || (automatic && ([type isEqual:BCMarker] || [type isEqual:@"app.rustyclipper.result"]
                                  || [type isEqual:@"app.blooddrop.result"]))) return @[];
        }
    }
    if (excluded(pb)) return @[];

    NSURL *dir = nil;
    NSMutableArray *paths = [NSMutableArray array];
    NSUInteger budget = 2 * BCMaxBytes;
    BOOL failed = NO;
    NSDictionary *native = nativeTypes();
    for (NSPasteboardItem *item in items) {
        if ([item.types containsObject:NSPasteboardTypeFileURL]) {
            NSString *value = [item stringForType:NSPasteboardTypeFileURL];
            NSURL *url = value ? [NSURL URLWithString:value] : nil;
            if (url.isFileURL && (!url.host.length || [url.host.lowercaseString isEqual:@"localhost"])
                && eligible(url.path)) [paths addObject:url.path];
            continue;
        }
        for (NSString *ext in @[@"png",@"jpg",@"heic",@"avif",@"webp",@"gif",@"pdf",@"tiff"]) {
            NSString *type = native[ext];
            if (![item.types containsObject:type]) continue;
            NSData *bytes = [item dataForType:type];
            if (!bytes.length) continue;
            if (bytes.length > BCMaxBytes || bytes.length > budget) { failed = YES; break; }
            budget -= bytes.length;
            if (!dir) dir = newCapture();
            NSString *name = [NSString stringWithFormat:@"Clipboard %lu.%@", (unsigned long)paths.count + 1, ext];
            NSURL *url = [dir URLByAppendingPathComponent:name];
            if (!url || ![bytes writeToURL:url options:NSDataWritingWithoutOverwriting error:nil]
                || chmod(url.fileSystemRepresentation, 0600)) { failed = YES; break; }
            [paths addObject:url.path];
            break;
        }
        if (failed) break;
    }
    if (failed || pb.changeCount != revision) {
        if (dir) [NSFileManager.defaultManager removeItemAtURL:dir error:nil];
        return @[];
    }
    // A mixed paste can still contribute files, but cannot replace unrelated entries.
    if (automatic && paths.count == items.count) captured = [paths copy];
    return [paths copy];
}

NSArray<NSString *> *BCPaste(BOOL automatic) {
    if (automatic && !collecting) return @[];
    NSPasteboard *pb = board();
    NSInteger revision = pb.changeCount;
    if (automatic && seen == revision) return @[];
    seen = revision;
    captured = nil;
    return readItems(pb, revision, automatic);
}

NSArray<NSString *> *BCIngestDrop(NSPasteboard *pb) {
    return readItems(pb, pb.changeCount, NO);
}

static BOOL publish(NSArray<NSString *> *paths, BOOL conditional) {
    if (!paths.count || paths.count > 64) return NO;
    NSMutableArray *writers = [NSMutableArray arrayWithCapacity:paths.count];
    for (NSString *path in paths) {
        if (!eligible(path)) return NO;
        NSURL *url = [NSURL fileURLWithPath:path];
        NSPasteboardItem *item = [NSPasteboardItem new];
        if (![item setString:url.absoluteString forType:NSPasteboardTypeFileURL]
            || ![item setString:@"1" forType:BCMarker]) return NO;
        // A single image can be pasted directly into an image editor. For a
        // batch, publish only file references to avoid losing all but one item.
        NSString *ext = path.pathExtension.lowercaseString;
        NSString *type = nativeTypes()[[ext isEqual:@"jpeg"] ? @"jpg" : [ext isEqual:@"tif"] ? @"tiff" : ext];
        if (paths.count == 1 && type && ![type isEqual:NSPasteboardTypePDF]) {
            NSNumber *size = nil;
            if ([url getResourceValue:&size forKey:NSURLFileSizeKey error:nil]
                && size.unsignedLongLongValue <= BCMaxBytes) {
                NSData *data = [NSData dataWithContentsOfURL:url];
                if (data.length) [item setData:data forType:type];
            }
        }
        [writers addObject:item];
    }
    NSPasteboard *pb = board();
    if (conditional && (excluded(pb) || pb.changeCount != seen)) return NO;
    captured = nil;
    NSInteger cleared = [pb clearContents];
    if (pb.changeCount != cleared || ![pb writeObjects:writers]) return NO;
    // A copy made late in a capture's lifetime still needs time for the
    // receiving application to import it. Never touch user-owned folders.
    for (NSString *path in paths) {
        NSURL *dir = [NSURL fileURLWithPath:path].URLByDeletingLastPathComponent;
        struct stat info;
        if ([dir.URLByDeletingLastPathComponent.path isEqual:captureRoot().path]
            && [[NSUUID alloc] initWithUUIDString:dir.lastPathComponent]
            && privateFolder(dir, &info)) {
            [NSFileManager.defaultManager setAttributes:@{NSFileModificationDate:NSDate.date}
                                           ofItemAtPath:dir.path error:nil];
        }
    }
    return YES;
}

BOOL BCCopy(NSArray<NSString *> *paths) {
    return publish(paths, NO);
}

BOOL BCReplaceIfUnchanged(NSArray<NSString *> *sourcePaths, NSArray<NSString *> *results) {
    if (!collecting || !sourcePaths.count || results.count != sourcePaths.count
        || ![captured isEqualToArray:sourcePaths] || board().changeCount != seen) return NO;
    return publish(results, YES);
}
