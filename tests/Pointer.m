// Add only the cursor and a click ring from the injected input trace.
// The offscreen host returns the app surface without a hardware pointer.
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

int main(void) {
    const size_t w=916,h=608, length=w*h*4;
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    int pressed = -30, count = 0;
    char line[256];
    while (fgets(line,sizeof line,stdin)) @autoreleasepool {
        int frame, x, y, event;
        if (sscanf(line,"%d %d %d %d",&frame,&x,&y,&event)!=4) continue;
        if (frame != count++) return 1;
        if (event == 4) pressed = frame;
        NSString *path = [NSString stringWithFormat:@"frames/%d.bgra",frame];
        NSMutableData *pixels = [NSMutableData dataWithContentsOfFile:path];
        if (pixels.length != length) return 1;
        CGContextRef ctx = CGBitmapContextCreate(pixels.mutableBytes,w,h,8,w*4,space,
            kCGBitmapByteOrder32Little|kCGImageAlphaPremultipliedFirst);
        if (!ctx) return 1;
        CGContextTranslateCTM(ctx,x*2,h-y*2);
        CGContextScaleCTM(ctx,2,-2);
        float t = (frame-pressed)/12.f;
        if (t < 1) {
            float r = 5+18*t;
            CGContextSetRGBStrokeColor(ctx,0.9,0.06,0.21,1-t);
            CGContextSetLineWidth(ctx,2);
            CGContextStrokeEllipseInRect(ctx,CGRectMake(-r,-r,2*r,2*r));
            if (t < 0.25f) CGContextScaleCTM(ctx,.84,.84);
        }
        CGContextSetLineJoin(ctx,kCGLineJoinRound);
        CGContextSetLineWidth(ctx,1.45);
        CGContextSetRGBFillColor(ctx,0.09,0.07,0.08,1);
        CGContextSetRGBStrokeColor(ctx,1,1,1,1);
        const CGPoint points[]={{0,0},{0,17},{4.1,13},{7.3,20},{10.2,18.7},{7,12},{12.7,12}};
        CGContextAddLines(ctx,points,7);
        CGContextClosePath(ctx);
        CGContextDrawPath(ctx,kCGPathFillStroke);
        CGContextRelease(ctx);
        if (fwrite(pixels.bytes,1,length,stdout)!=length) return 1;
    }
    CGColorSpaceRelease(space);
    return count==300 ? 0 : 1;
}
