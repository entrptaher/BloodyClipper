// Build with clang -fobjc-arc -framework Foundation macos/Worker{,Tests}.m -o /tmp/worker-tests
// Run with the absolute path to the RustyClipper CLI as the only argument.
#import <Foundation/Foundation.h>
#include <signal.h>

extern BOOL BCStart(NSString *, NSArray *, NSString *, BOOL, NSString *, NSUInteger);
extern void BCCancel(void);
static NSUInteger expected;
static NSDictionary *result;

void BCFinished(NSUInteger jobID, NSDictionary *report) {
    NSCAssert(NSThread.isMainThread && jobID == expected && result == nil, @"Late or duplicate callback");
    result = report;
}

static void until(BOOL (^finished)(void)) {
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:10];
    while (!finished()) {
        NSCAssert(deadline.timeIntervalSinceNow > 0, @"Timed out");
        [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    }
}

static void submit(NSString *tool, NSArray *files, NSString *cap) {
    result = nil;
    expected++;
    NSCAssert(BCStart(tool, files, cap, NO, @"balanced", expected), @"Start failed");
    NSCAssert(!BCStart(tool, files, cap, NO, @"small", expected + 1), @"Accepted overlapping job");
}

static void waitForReport(BOOL success) {
    until(^BOOL { return result != nil; });
    NSCAssert([result[@"ok"] boolValue] == success, @"Unexpected response: %@", result);
    if (!success) NSCAssert([result[@"error"] length] > 0, @"Missing diagnostic");
}

static void writeText(NSString *path, NSString *text) {
    NSCAssert([text writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil], @"Cannot write fixture");
}

int main(int argc, const char **argv) {
    @autoreleasepool {
        if (argc != 2) return 2;
        NSString *engine = @(argv[1]);
        NSFileManager *fm = NSFileManager.defaultManager;
        NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
        NSCAssert([fm createDirectoryAtPath:dir withIntermediateDirectories:NO attributes:nil error:nil], @"No scratch directory");
        NSString *source = [dir stringByAppendingPathComponent:@"--file with spaces.svg"];
        NSString *missing = [dir stringByAppendingPathComponent:@"missing.jpg"];
        NSString *script = [dir stringByAppendingPathComponent:@"test-worker"];
        NSString *marker = [script stringByAppendingString:@".child"];
        @try {
            NSString *svg = @"<svg xmlns='http://www.w3.org/2000/svg' width='80' height='80'><rect width='80' height='80' fill='blue'/></svg>";
            writeText(source, svg);
            for (NSString *mode in @[@"smart",@"lossless",@"aggressive"]) {
                result = nil;
                expected++;
                NSCAssert(BCStart(engine,@[source],@"",NO,mode,expected),@"Uncapped launch failed");
                waitForReport(YES);
            }
            result = nil;
            expected++;
            NSCAssert(BCStart(engine,@[source],@"1B",YES,@"smart",expected),@"Per-file launch failed");
            waitForReport(NO);
            submit(engine, @[source], @"2MB");
            waitForReport(YES);
            NSCAssert(![result[@"written"] boolValue] && result[@"files"][0][@"output"] == NSNull.null,
                      @"A retained original is a successful job");
            writeText(source, [svg stringByPaddingToLength:30000 withString:@" " startingAtIndex:0]);
            submit(engine, @[source], @"2MB");
            waitForReport(YES);
            NSCAssert([result[@"written"] boolValue] && [result[@"after"] integerValue] < 30000 &&
                      [fm fileExistsAtPath:result[@"files"][0][@"output"]], @"No compressed file");
            submit(engine, @[source, missing], @"2MB");
            waitForReport(NO);
            NSCAssert(![result[@"written"] boolValue] && [result[@"files"] count] == 2, @"Lost batch details");
            submit(engine, @[source], @"1B");
            waitForReport(NO);
            submit(missing, @[source], @"2MB");
            waitForReport(NO);
            writeText(script, @"#!/bin/sh\nhead -c 1000000 /dev/zero >&2\nprintf '{}'");
            NSCAssert([fm setAttributes:@{NSFilePosixPermissions:@0700} ofItemAtPath:script error:nil], @"No test executable");
            submit(script, @[source], @"2MB");
            waitForReport(NO);
            writeText(script, @"#!/bin/sh\nsleep 25 &\necho $! > \"$0.child\"\nwait\n");
            NSCAssert([fm setAttributes:@{NSFilePosixPermissions:@0700} ofItemAtPath:script error:nil], @"No test executable");
            submit(script, @[source], @"2MB");
            until(^BOOL { return [NSString stringWithContentsOfFile:marker encoding:NSUTF8StringEncoding error:nil].intValue > 1; });
            pid_t child = [NSString stringWithContentsOfFile:marker encoding:NSUTF8StringEncoding error:nil].intValue;
            BCCancel();
            submit(engine, @[source], @"2MB");
            waitForReport(YES);
            until(^BOOL { return kill(child, 0) == -1 && errno == ESRCH; });
            puts("Worker checks passed.");
        } @finally {
            [fm removeItemAtPath:dir error:nil];
        }
    }
    return 0;
}
