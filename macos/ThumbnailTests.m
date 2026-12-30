// Build with clang -fobjc-arc -framework Foundation -framework CoreGraphics
// -framework ImageIO -framework AVFoundation -framework CoreMedia macos/Thumbnails.m macos/ThumbnailTests.m
// Pass three local test fixtures (image, PDF, video). No window or clipboard.
#import <Foundation/Foundation.h>
#include <assert.h>
#include <string.h>

extern void bc_request_thumbnail(uint64_t id, const uint8_t *bytes, uint64_t n);
extern void bc_cancel_thumbnail(uint64_t id);
extern uint64_t bc_take_thumbnail(uint64_t id, uint8_t *dst, uint64_t n);
static NSUInteger count;

void BCThumbnailReady(uint64_t rowID) {
    assert(NSThread.isMainThread);
    assert(rowID >= 1 && rowID <= 3);
    uint8_t data[96 * 96 * 4];
    assert(bc_take_thumbnail(rowID, data, 4) == 0);
    assert(bc_take_thumbnail(rowID, data, sizeof(data)) == sizeof(data));
    assert(data[3] == 0 && data[(48*96+48)*4+3] == 255);
    assert(bc_take_thumbnail(rowID, data, sizeof(data)) == 0);
#ifdef BC_EXPORT_PREVIEWS
    NSString *file = [NSString stringWithFormat:@"thumb-%llu.rgba",rowID];
    assert([[NSData dataWithBytes:data length:sizeof(data)] writeToFile:file atomically:YES]);
#endif
    count++;
}

int main(int argc, const char **argv) {
    @autoreleasepool {
        assert(argc == 4);
        bc_request_thumbnail(4,(const uint8_t *)argv[1],strlen(argv[1]));
        bc_cancel_thumbnail(4);
        for (int i = 1; i <= 3; i++) {
            bc_request_thumbnail(i,(const uint8_t *)argv[i],strlen(argv[i]));
        }
        NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:12];
        while (count < 3 && deadline.timeIntervalSinceNow > 0)
            [NSRunLoop.mainRunLoop runMode:NSDefaultRunLoopMode beforeDate:deadline];
        assert(count == 3);
        puts("Three asynchronous preview checks passed.");
    }
}
