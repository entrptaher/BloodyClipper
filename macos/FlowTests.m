// A private board exercises the exact platform boundary used by the Blood runner.
// No menu bar item, foreground window or system clipboard in this harness.
#ifdef BC_CLIPBOARD_TESTS
#import "Clipboard.m"
#import "Bridge.m"
#include <assert.h>

void BCInstallDrop(void) {}
void BCCompact(void) {}
void BCHide(void) {}
void BCUpdateDrop(NSArray<NSString *> *files, NSInteger count, BOOL busy) {}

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
        const uint8_t *exe = (const uint8_t *)engine.UTF8String;
        const uint8_t *file = (const uint8_t *)source.UTF8String;
        assert(bc_submit(exe,strlen((const char *)exe),file,strlen((const char *)file),
                   (const uint8_t *)"2MB",3,(const uint8_t *)"balanced",8,17));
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
        [testBoard releaseGlobally];
        puts("Private clipboard → worker → copy-back → handoff checks passed.");
    }
}
#endif
