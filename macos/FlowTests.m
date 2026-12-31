// A private board exercises the exact platform boundary used by the Blood runner.
// No menu bar item, foreground window or system clipboard in this harness.
#ifdef BC_CLIPBOARD_TESTS
#import "Clipboard.m"
#import "Bridge.m"
#include <assert.h>
#include <poll.h>

NSView *BCTrayView(void) { return nil; }
void BCInstallDrop(void) {}
void BCCompact(void) {}
void BCHide(void) {}
void BCUpdateDrop(NSArray<NSString *> *files, NSInteger count, BOOL busy, BOOL showHandle) {
    (void)files; (void)count; (void)busy; (void)showHandle;
}

static BOOL readable(int fd) {
    struct pollfd watch = {.fd=fd, .events=POLLIN};
    assert(poll(&watch,1,0) >= 0);
    return (watch.revents & POLLIN) != 0;
}

static NSDictionary *nextEvent(void) {
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:12];
    uint64_t n;
    while (!(n = bc_poll())) {
        assert(deadline.timeIntervalSinceNow > 0);
        bc_wait();
    }
    NSMutableData *bytes = [NSMutableData dataWithLength:n];
    assert(bc_take(bytes.mutableBytes,n) == n);
    return [NSJSONSerialization JSONObjectWithData:bytes options:0 error:NULL];
}

int main(int argc, const char **argv) {
    @autoreleasepool {
        assert(argc == 3);
        NSString *engine = @(argv[1]);
        testBoard = [NSPasteboard pasteboardWithUniqueName];
        testRoot = [NSURL fileURLWithPath:@(argv[2]) isDirectory:YES];
        assert(bc_action(6,NULL,0,0,1));
        assert(bc_action(7,NULL,0,0,1));
        NSRect bounds = NSMakeRect(0,0,458,304);
        assert(NSEqualPoints(menuAnchor(bounds,YES,142,14,94),NSMakePoint(302,94)));
        assert(NSEqualPoints(menuAnchor(bounds,NO,142,14,94),NSMakePoint(302,210)));
        assert(NSEqualPoints(menuAnchor(bounds,YES,110,111,94),NSMakePoint(237,94)));
        assert(!bc_poll());
        NSBitmapImageRep *bitmap = [[NSBitmapImageRep alloc]
            initWithBitmapDataPlanes:NULL pixelsWide:512 pixelsHigh:512
            bitsPerSample:8 samplesPerPixel:3 hasAlpha:NO isPlanar:NO
            colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
        for (NSInteger y=0; y<512; y++) {
            uint8_t *row = bitmap.bitmapData+y*bitmap.bytesPerRow;
            for (NSInteger x=0; x<512; x++) {
                row[x*3] = x/2;
                row[x*3+1] = y/2;
                row[x*3+2] = (x*17+y*79)%251;
            }
        }
        NSData *original = [bitmap representationUsingType:NSBitmapImageFileTypeJPEG
            properties:@{NSImageCompressionFactor:@1}];
        [testBoard clearContents];
        assert([testBoard setData:original forType:@"public.jpeg"]);
        NSDictionary *arrival = nextEvent();
        assert([arrival[@"kind"] isEqual:@"collected"] && [arrival[@"items"] count]==1);
        NSString *source = arrival[@"items"][0][@"path"];
        assert([original isEqual:[NSData dataWithContentsOfFile:source]]);
        // A quality warning must never silently replace a clipboard payload.
        for (NSString *info in @[@"Detail risk · Try ~24 MB · H.264", @"JPEG · Sample PSNR 23.1 dB · Check detail"]) {
            currentJob = 16;
            currentPaths = @[source];
            BCFinished(16,@{@"ok":@YES,@"files":@[@{@"input":source,@"output":@"/mock/file.jpg",
                @"before":@5000,@"after":@3000,@"info":info}]});
            NSDictionary *warning = nextEvent();
            assert([warning[@"kind"] isEqual:@"done"]);
            assert([warning[@"note"] containsString:@"detail"] || [warning[@"note"] containsString:@"24 MB"]);
            assert([original isEqual:[testBoard dataForType:@"public.jpeg"]]);
        }
        currentJob = 16;
        currentPaths = @[source];
        BCFinished(16,@{@"ok":@NO,@"files":@[@{@"error":@"Quality risk · Try ~24 MB or trim"}]});
        assert([nextEvent()[@"note"] containsString:@"24 MB"]);
        const uint8_t *exe = (const uint8_t *)engine.UTF8String;
        const uint8_t *file = (const uint8_t *)source.UTF8String;
        assert(bc_submit(exe,strlen((const char *)exe),file,strlen((const char *)file),
                   (const uint8_t *)"2MB",3,0,(const uint8_t *)"balanced",8,17));
        NSDictionary *completion = nextEvent();
        assert([completion[@"job"] isEqual:@17] && [completion[@"kind"] isEqual:@"done"]);
        NSString *output = completion[@"items"][0][@"result"];
        NSData *data = [NSData dataWithContentsOfFile:output];
        assert(data.length && data.length < original.length);
        assert([data isEqual:[testBoard dataForType:@"public.jpeg"]]);
        assert([original isEqual:[NSData dataWithContentsOfFile:source]]);
        assert(!bc_poll()); // skip our own write
        BCShared(@[output]);
        NSDictionary *sent = nextEvent();
        assert([sent[@"kind"] isEqual:@"shared"] && [sent[@"items"][0][@"path"] isEqual:output]);
        // CLI completion above used the run loop alone. Desktop bursts share
        // one wake token until the final queued event has actually been taken.
        BCReceiveFiles(@[source]);
        int fd = bc_events_fd();
        assert(fd >= 0 && fd == bc_events_fd() && readable(fd));
        assert(fcntl(fd, F_GETFD) & FD_CLOEXEC);
        BCShared(@[output]);
        assert([nextEvent()[@"kind"] isEqual:@"added"] && readable(fd));
        assert([nextEvent()[@"kind"] isEqual:@"shared"] && !readable(fd));
        BCReceiveFiles(@[source]);
        assert(readable(fd) && [nextEvent()[@"kind"] isEqual:@"added"] && !readable(fd));
        bc_close_events();
        // Register volatile values only. Verify legacy limits migrate once
        // and an explicitly cleared cap wins over a stale TotalMB key.
        NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
        for (NSDictionary *keys in @[
            @{@"TotalMB":@25, @"Quality":@"small"},
            @{@"TotalMB":@25, @"LimitBytes":@0, @"Quality":@"high"},
            @{@"TotalMB":@25, @"LimitBytes":@2500000, @"PerFile":@YES, @"Quality":@"lossless"}]) {
            [prefs registerDefaults:keys];
            restoreSettings();
            NSDictionary *cap = nil, *mode = nil;
            while (bc_poll()) {
                NSDictionary *event = nextEvent();
                if ([event[@"kind"] isEqual:@"limit"]) cap = event;
                if ([event[@"kind"] isEqual:@"quality"]) mode = event;
            }
            assert([cap[@"job"] isEqual:keys[@"LimitBytes"] ?: @25000000]);
            assert([cap[@"note"] isEqual:keys[@"PerFile"] ? @"each" : @""]);
            NSString *expected = @{@"small":@"aggressive",@"high":@"smart",@"lossless":@"lossless"}[keys[@"Quality"]];
            assert([mode[@"note"] isEqual:expected]);
        }
        [testBoard releaseGlobally];
        puts("Private clipboard → worker → copy-back → handoff checks passed.");
    }
}
#endif
