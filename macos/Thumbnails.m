// Local row previews. The UI thread owns requests and ready textures;
// a bounded worker queue opens files and decodes only the first frame/page.
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <ImageIO/ImageIO.h>
#import <AVFoundation/AVFoundation.h>
#include <sys/stat.h>
#include <sys/mount.h>

extern void BCThumbnailReady(uint64_t rowID);

enum { Side = 96, ThumbnailBytes = Side * Side * 4 };
static NSMutableDictionary<NSNumber *, NSBlockOperation *> *pending;
static NSMutableDictionary<NSNumber *, NSData *> *ready;
static NSOperationQueue *queue;

static NSData *tile(CGImageRef image, CGPDFPageRef page, BOOL video) {
    if (!image && !page) return nil;
    NSMutableData *pixels = [NSMutableData dataWithLength:ThumbnailBytes];
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef ctx = CGBitmapContextCreate(pixels.mutableBytes,Side,Side,8,Side*4,space,
        kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(space);
    if (!ctx) return nil;
    CGRect rect = CGRectMake(0,0,Side,Side);
    // Leave the outer corners transparent in both appearances.
    CGPathRef clip = CGPathCreateWithRoundedRect(rect,17,17,NULL);
    CGContextAddPath(ctx,clip);
    CGContextClip(ctx);
    CGPathRelease(clip);
    if (page) {
        CGContextSetRGBFillColor(ctx,1,1,1,1);
        CGContextFillRect(ctx,rect);
        CGContextConcatCTM(ctx,CGPDFPageGetDrawingTransform(page,kCGPDFCropBox,rect,0,true));
        CGContextDrawPDFPage(ctx,page);
    } else {
        CGContextSetRGBFillColor(ctx,0.17,0.11,0.14,1);
        CGContextFillRect(ctx,rect);
        CGFloat w = CGImageGetWidth(image), h = CGImageGetHeight(image);
        CGFloat scale = Side / MAX(1, MIN(w,h));
        CGContextSetInterpolationQuality(ctx,kCGInterpolationHigh);
        CGContextDrawImage(ctx,CGRectMake((Side-w*scale)/2,(Side-h*scale)/2,w*scale,h*scale),image);
    }
    if (video) {
        CGContextSetRGBFillColor(ctx,0,0,0,0.54);
        CGContextFillEllipseInRect(ctx,CGRectMake(23,23,50,50));
        CGContextSetRGBFillColor(ctx,1,1,1,1);
        CGContextMoveToPoint(ctx,42,36);
        CGContextAddLineToPoint(ctx,61,48);
        CGContextAddLineToPoint(ctx,42,60);
        CGContextClosePath(ctx);
        CGContextFillPath(ctx);
    }
    CGContextRelease(ctx);
    return pixels;
}

static NSData *still(NSURL *url) {
    CGImageSourceRef source = CGImageSourceCreateWithURL((__bridge CFURLRef)url,
        (__bridge CFDictionaryRef)@{(id)kCGImageSourceShouldCache:@NO});
    if (!source) return nil;
    NSData *result = nil;
    NSDictionary *meta = CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(source,0,NULL));
    CGFloat w = [meta[(id)kCGImagePropertyPixelWidth] doubleValue];
    CGFloat h = [meta[(id)kCGImagePropertyPixelHeight] doubleValue];
    if (w > 0 && h > 0 && w*h <= 100000000 && MAX(w,h) <= 65536) {
        NSDictionary *opts = @{(id)kCGImageSourceCreateThumbnailFromImageAlways:@YES,
            (id)kCGImageSourceCreateThumbnailWithTransform:@YES,
            (id)kCGImageSourceThumbnailMaxPixelSize:@(Side*2)};
        CGImageRef frame = CGImageSourceCreateThumbnailAtIndex(source,0,(__bridge CFDictionaryRef)opts);
        result = tile(frame,NULL,NO);
        if (frame) CGImageRelease(frame);
    }
    CFRelease(source);
    return result;
}

static NSData *firstPage(NSURL *url) {
    CGPDFDocumentRef pdf = CGPDFDocumentCreateWithURL((__bridge CFURLRef)url);
    if (!pdf) return nil;
    NSData *result = nil;
    if (!CGPDFDocumentIsEncrypted(pdf) && CGPDFDocumentGetNumberOfPages(pdf)) {
        result = tile(NULL,CGPDFDocumentGetPage(pdf,1),NO);
    }
    CGPDFDocumentRelease(pdf);
    return result;
}

static NSData *firstFrame(NSURL *url) {
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:url options:@{
        AVURLAssetReferenceRestrictionsKey:@(AVAssetReferenceRestrictionForbidAll),
        AVURLAssetShouldSupportAliasDataReferencesKey:@NO
    }];
    AVAssetImageGenerator *gen = [AVAssetImageGenerator assetImageGeneratorWithAsset:asset];
    gen.appliesPreferredTrackTransform = YES;
    gen.maximumSize = CGSizeMake(Side*2,Side*2);
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    __block NSData *pixels = nil;
    [gen generateCGImageAsynchronouslyForTime:kCMTimeZero completionHandler:^(CGImageRef image, CMTime actual, NSError *error){
        (void)actual; (void)error;
        pixels = tile(image,NULL,YES);
        dispatch_semaphore_signal(done);
    }];
    if (dispatch_semaphore_wait(done,dispatch_time(DISPATCH_TIME_NOW,3*NSEC_PER_SEC))) {
        [gen cancelAllCGImageGeneration];
        return nil;
    }
    return pixels;
}

static NSData *preview(NSString *path) {
    const char *file = path.fileSystemRepresentation;
    struct stat st;
    struct statfs fs;
    if (!file || lstat(file,&st) || !S_ISREG(st.st_mode) || st.st_size <= 0 ||
        (st.st_flags & SF_DATALESS) || statfs(file,&fs) || !(fs.f_flags & MNT_LOCAL)) return nil;
    NSString *ext = path.pathExtension.lowercaseString;
    NSURL *url = [NSURL fileURLWithPath:path isDirectory:NO];
    if ([@[@"mov",@"mp4",@"m4v",@"webm",@"mkv"] containsObject:ext]) return firstFrame(url);
    if (st.st_size > 128 * 1024 * 1024) return nil;
    if ([ext isEqual:@"pdf"]) return firstPage(url);
    if ([@[@"jpg",@"jpeg",@"png",@"gif",@"webp",@"bmp",@"tif",@"tiff",@"heic",@"heif",@"avif"] containsObject:ext])
        return still(url);
    return nil;
}

void bc_cancel_thumbnail(uint64_t rowID) {
    NSNumber *key = @(rowID);
    [pending[key] cancel];
    [pending removeObjectForKey:key];
    [ready removeObjectForKey:key];
}

void bc_request_thumbnail(uint64_t rowID, const uint8_t *bytes, uint64_t n) {
    @autoreleasepool {
        if (!rowID || !bytes || !n) return;
        NSString *path = [[NSString alloc] initWithBytes:bytes length:n encoding:NSUTF8StringEncoding];
        if (!path.isAbsolutePath) return;
        if (!queue) {
            queue = [NSOperationQueue new];
            queue.maxConcurrentOperationCount = 2;
            queue.qualityOfService = NSQualityOfServiceUtility;
            pending = [NSMutableDictionary new];
            ready = [NSMutableDictionary new];
        }
        bc_cancel_thumbnail(rowID);
        NSNumber *key = @(rowID);
        NSBlockOperation *op = [NSBlockOperation new];
        __weak NSBlockOperation *weakOp = op;
        [op addExecutionBlock:^{
            @autoreleasepool {
                NSData *data = preview(path);
                dispatch_async(dispatch_get_main_queue(), ^{
                    NSBlockOperation *request = weakOp;
                    if (!request || pending[key] != request) return;
                    [pending removeObjectForKey:key];
                    if (data) {
                        ready[key] = data;
                        BCThumbnailReady(rowID);
                    }
                });
            }
        }];
        pending[key] = op;
        [queue addOperation:op];
    }
}

uint64_t bc_take_thumbnail(uint64_t rowID, uint8_t *dst, uint64_t n) {
    NSData *data = ready[@(rowID)];
    if (data.length != ThumbnailBytes || !dst || n < data.length) return 0;
    memcpy(dst,data.bytes,data.length);
    [ready removeObjectForKey:@(rowID)];
    return data.length;
}
