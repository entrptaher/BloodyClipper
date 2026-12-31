// clang -fobjc-arc -framework Foundation macos/Worker.m …
#import <Foundation/Foundation.h>
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <spawn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>
#include <crt_externs.h>

extern void BCFinished(NSUInteger jobID, NSDictionary *report);

@interface BCWorkerJob : NSObject
@property(nonatomic) BOOL cancelled;
@property(nonatomic) pid_t pid;
@end
@implementation BCWorkerJob
@end

// Only the main thread owns this slot. The serial queue also orders a new
// launch after the previous group was killed and its leader was reaped.
static BCWorkerJob *activeJob;

static NSDictionary *failure(NSString *reason) {
    return @{@"ok": @NO, @"written": @NO, @"before": @0, @"after": @0,
             @"files": @[], @"error": reason};
}

static BOOL isFlag(id value) {
    return [value isKindOfClass:NSNumber.class] &&
        CFGetTypeID((__bridge CFTypeRef)value) == CFBooleanGetTypeID();
}

static BOOL isCount(id value) {
    return [value isKindOfClass:NSNumber.class] && !isFlag(value) &&
        !CFNumberIsFloatType((__bridge CFNumberRef)value) && [value compare:@0] != NSOrderedAscending;
}

static BOOL validReport(NSDictionary *report, NSArray<NSString *> *paths) {
    if (![report isKindOfClass:NSDictionary.class] || !isFlag(report[@"ok"]) ||
        !isFlag(report[@"written"]) || !isCount(report[@"before"]) || !isCount(report[@"after"])) return NO;
    NSArray *files = report[@"files"];
    if (![files isKindOfClass:NSArray.class] || files.count != paths.count) return NO;
    BOOL written = NO;
    uint64_t before = 0, after = 0;
    for (NSUInteger i = 0; i < paths.count; i++) {
        NSDictionary *file = files[i];
        if (![file isKindOfClass:NSDictionary.class] || ![paths[i] isEqual:file[@"input"]] ||
            !isFlag(file[@"published"]) || !isCount(file[@"before"]) || !isCount(file[@"after"])) return NO;
        id error = file[@"error"];
        if (error && error != NSNull.null && ![error isKindOfClass:NSString.class]) return NO;
        if ([report[@"ok"] boolValue] && error && error != NSNull.null) return NO;
        if (!error || error == NSNull.null) {
            if (__builtin_add_overflow(before, [file[@"before"] unsignedLongLongValue], &before) ||
                __builtin_add_overflow(after, [file[@"after"] unsignedLongLongValue], &after)) return NO;
        }
        NSString *output = file[@"output"];
        // A retained original has a null output even on success.
        if ((id)output == NSNull.null) {
            if ([report[@"ok"] boolValue] && ![file[@"before"] isEqual:file[@"after"]]) return NO;
            continue;
        }
        if (![output isKindOfClass:NSString.class] || !output.isAbsolutePath ||
            ![file[@"published"] boolValue] || [paths containsObject:output]) return NO;
        NSDictionary *attr = [NSFileManager.defaultManager attributesOfItemAtPath:output error:nil];
        if (![attr[NSFileType] isEqual:NSFileTypeRegular] ||
            ![attr[NSFileSize] isEqual:file[@"after"]]) return NO;
        written = YES;
    }
    return written == [report[@"written"] boolValue] &&
        [report[@"before"] isEqual:@(before)] && [report[@"after"] isEqual:@(after)];
}

static NSData *readResult(FILE *stream, size_t limit) {
    rewind(stream);
    NSMutableData *data = [NSMutableData dataWithLength:limit];
    data.length = fread(data.mutableBytes, 1, limit, stream);
    return data;
}

static NSDictionary *runEngine(BCWorkerJob *job, NSString *engine, NSArray<NSString *> *paths,
                                NSString *limit, BOOL each, NSString *quality, FILE *out, FILE *err) {
    NSMutableArray<NSString *> *args = [@[engine, @"compress", @"--json"] mutableCopy];
    if (limit.length) [args addObjectsFromArray:@[each ? @"--max-size" : @"--total",limit]];
    [args addObjectsFromArray:@[@"--quality",quality,@"--"]];
    [args addObjectsFromArray:paths];
    char **argv = calloc(args.count + 1, sizeof(char *));
    if (!argv) return failure(@"Out of memory.");
    posix_spawnattr_t attr = NULL;
    posix_spawn_file_actions_t actions = NULL;
    pid_t pid = 0;
    int rc = posix_spawnattr_init(&attr);
    if (!rc) rc = posix_spawnattr_setflags(&attr, POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_CLOEXEC_DEFAULT);
    if (!rc) rc = posix_spawnattr_setpgroup(&attr, 0);
    if (!rc) rc = posix_spawn_file_actions_init(&actions);
    if (!rc) rc = posix_spawn_file_actions_addopen(&actions, STDIN_FILENO, "/dev/null", O_RDONLY, 0);
    if (!rc) rc = posix_spawn_file_actions_adddup2(&actions, fileno(out), STDOUT_FILENO);
    if (!rc) rc = posix_spawn_file_actions_adddup2(&actions, fileno(err), STDERR_FILENO);
    for (NSUInteger i = 0; !rc && i < args.count; i++) {
        argv[i] = (char *)args[i].UTF8String;
        if (!argv[i] || strlen(argv[i]) != [args[i] lengthOfBytesUsingEncoding:NSUTF8StringEncoding]) rc = EINVAL;
    }
    if (!rc) rc = posix_spawn(&pid, argv[0], &actions, &attr, argv, *_NSGetEnviron());
    if (actions) posix_spawn_file_actions_destroy(&actions);
    if (attr) posix_spawnattr_destroy(&attr);
    free(argv);
    if (rc) return failure([NSString stringWithFormat:@"Cannot start RustyClipper: %s", strerror(rc)]);

    @synchronized (job) {
        job.pid = pid;
        if (job.cancelled) kill(-pid, SIGKILL);
    }
    // Keep the leader's PID reserved until cancellation can no longer use it.
    siginfo_t info = {0};
    while (waitid(P_PID, (id_t)pid, &info, WEXITED | WNOWAIT) == -1 && errno == EINTR) {}
    @synchronized (job) { job.pid = 0; }
    int status = 0;
    pid_t ended;
    do { ended = waitpid(pid, &status, 0); } while (ended == -1 && errno == EINTR);
    if (ended != pid || !WIFEXITED(status)) return failure(@"Compression process stopped unexpectedly.");

    NSData *json = readResult(out, 4 * 1024 * 1024);
    NSDictionary *report = json.length ? [NSJSONSerialization JSONObjectWithData:json options:0 error:nil] : nil;
    BOOL success = WEXITSTATUS(status) == 0;
    if (success && validReport(report, paths) && [report[@"ok"] boolValue]) return report;
    if (success) return failure(@"Invalid report from RustyClipper.");

    NSString *message = [[NSString alloc] initWithData:readResult(err, 4096) encoding:NSUTF8StringEncoding];
    message = [message componentsSeparatedByString:@"\n"].firstObject;
    if (!message.length) message = [NSString stringWithFormat:@"RustyClipper exited with status %d.", WEXITSTATUS(status)];
    if (!validReport(report, paths) || [report[@"ok"] boolValue]) return failure(message);
    NSMutableDictionary *result = report.mutableCopy;
    result[@"error"] = message;
    return result;
}

BOOL BCStart(NSString *engine, NSArray<NSString *> *paths, NSString *limit, BOOL each, NSString *quality, NSUInteger jobID) {
    if (!NSThread.isMainThread || activeJob || !engine.isAbsolutePath || !paths.count ||
        !limit || ![@[@"smart",@"lossless",@"aggressive",@"balanced", @"high", @"small"] containsObject:quality]) return NO;
    for (NSString *path in paths) if (![path isKindOfClass:NSString.class] || !path.isAbsolutePath) return NO;
    NSArray *files = [[NSArray alloc] initWithArray:paths copyItems:YES];
    engine = engine.copy;
    limit = limit.copy;
    quality = quality.copy;
    static dispatch_queue_t worker;
    if (!worker) worker = dispatch_queue_create("app.bloodyclipper.worker", DISPATCH_QUEUE_SERIAL);
    BCWorkerJob *job = [BCWorkerJob new];
    activeJob = job;
    dispatch_async(worker, ^{
        @autoreleasepool {
            @synchronized (job) { if (job.cancelled) return; }
            // Anonymous temporary streams cannot fill up and block each other
            // like stdout/stderr pipes. Only bounded data is read into memory.
            FILE *out = tmpfile(), *err = tmpfile();
            NSDictionary *report = out && err ? runEngine(job, engine, files, limit, each, quality, out, err)
                                               : failure(@"Cannot open temporary files.");
            if (out) fclose(out);
            if (err) fclose(err);
            dispatch_async(dispatch_get_main_queue(), ^{
                if (activeJob != job) return;
                activeJob = nil;
                BCFinished(jobID, report);
            });
        }
    });
    return YES;
}

void BCCancel(void) {
    NSCAssert(NSThread.isMainThread, @"BCCancel runs on the main thread");
    BCWorkerJob *job = activeJob;
    activeJob = nil;
    @synchronized (job) {
        job.cancelled = YES;
        if (job.pid > 0) kill(-job.pid, SIGKILL);
    }
}
