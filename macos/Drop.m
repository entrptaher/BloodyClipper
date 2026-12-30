// AppKit file exchange for the Blood UI shell. All entry points run on the main thread.
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>

extern void BCReceiveFiles(NSArray<NSString *> *paths);
extern void BCShared(NSArray<NSString *> *paths);

void BCInstallDrop(void);
void BCCompact(void);
void BCHide(void);
void BCUpdateDrop(NSArray<NSString *> *readyPaths, NSInteger count, BOOL busy, BOOL showHandle);

static NSColor *rose(void) {
    return [NSColor colorWithSRGBRed:0.93 green:0.055 blue:0.23 alpha:1];
}

static BOOL reduceMotion(void) {
    return NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
}

// File URLs only. Never advertise a path as plain text to a chat composer.
static NSArray<NSDraggingItem *> *dragItems(NSArray<NSString *> *paths, NSPoint at) {
    NSMutableArray *items = NSMutableArray.array;
    for (NSString *path in paths) {
        BOOL directory = NO;
        if (!path.isAbsolutePath ||
            ![NSFileManager.defaultManager fileExistsAtPath:path isDirectory:&directory] ||
            directory) return nil; // Do not silently share a partial selection.
        NSPasteboardItem *item = [NSPasteboardItem new];
        if (![item setString:[NSURL fileURLWithPath:path].absoluteString forType:NSPasteboardTypeFileURL]) return nil;
        NSDraggingItem *drag = [[NSDraggingItem alloc] initWithPasteboardWriter:item];
        NSImage *icon = [NSWorkspace.sharedWorkspace iconForFile:path];
        [drag setDraggingFrame:NSMakeRect(at.x-21, at.y-21, 42, 42) contents:icon];
        [items addObject:drag];
    }
    return items;
}

extern NSArray<NSString *> *BCIngestDrop(NSPasteboard *board);
static NSArray<NSPasteboardType> *dropTypes(void) {
    return @[NSPasteboardTypeFileURL, NSPasteboardTypePNG, NSPasteboardTypeTIFF,
        NSPasteboardTypePDF, @"public.jpeg", @"public.heic", @"public.avif",
        @"org.webmproject.webp", @"com.compuserve.gif"];
}

@interface BCDropView : NSView <NSDraggingSource>
@property BOOL compact;
@property BOOL exportHandle;
@property BOOL activeDrop;
@property BOOL busy;
@property NSInteger count;
@property(copy) NSArray<NSString *> *ready;
@property(copy) NSArray<NSString *> *held;
@property NSPoint downScreen;
@property NSPoint offset;
@property BOOL moved;
@property BOOL pressed;
@property(strong) NSTrackingArea *tracking;
@property(strong) CAShapeLayer *spinner;
- (void)refresh;
- (void)pulse;
@end

// Register the window itself so every part of the tray accepts Finder files.
// AppKit forwards drag operations to its delegate. Preserve the Blood shell's
// delegate (including its live resize, close, display and focus callbacks).
@interface BCReceiver : NSObject <NSWindowDelegate, NSDraggingDestination>
@property(weak) id<NSWindowDelegate> downstream;
@property(weak) BCDropView *icon;
@property(strong) CALayer *outline;
@end

@interface BCDropController : NSObject
@property(weak) NSWindow *tray;
@property(strong) NSPanel *bubble;
@property(strong) BCReceiver *receiver;
@property(strong) BCReceiver *bubbleReceiver;
@property(strong) BCDropView *grip;
@property(strong) BCDropView *handle;
@property(strong) BCDropView *drop;
@property(strong) NSStatusItem *status;
@property BOOL hasPosition;
- (void)show:(id)sender;
- (void)mini:(id)sender;
- (void)hide:(id)sender;
- (void)install:(NSWindow *)window;
- (void)installControls:(NSView *)root;
@end

static BCDropController *controller;
NSView *BCTrayView(void) { return controller.tray.contentView; }

@interface BCMoveArea : NSView
@end
@implementation BCMoveArea
- (void)mouseDown:(NSEvent *)event { [self.window performWindowDragWithEvent:event]; }
- (void)resetCursorRects { [self addCursorRect:self.bounds cursor:NSCursor.openHandCursor]; }
@end

@implementation BCReceiver
- (BOOL)respondsToSelector:(SEL)sel {
    return [super respondsToSelector:sel] || [self.downstream respondsToSelector:sel];
}
- (id)forwardingTargetForSelector:(SEL)sel {
    return [self.downstream respondsToSelector:sel] ? self.downstream :
        [super forwardingTargetForSelector:sel];
}
- (void)highlight:(BOOL)on {
    if (self.icon.activeDrop == on) return;
    self.icon.activeDrop = on;
    self.icon.needsDisplay = YES;
    self.outline.hidden = !on;
    if (on) [self.icon pulse];
}
- (NSDragOperation)draggingEntered:(id<NSDraggingInfo>)info {
    BOOL accepts = ![info.draggingSource isKindOfClass:BCDropView.class] &&
        (info.draggingSourceOperationMask & NSDragOperationCopy) &&
        [info.draggingPasteboard availableTypeFromArray:dropTypes()] != nil;
    [self highlight:accepts];
    return accepts ? NSDragOperationCopy : NSDragOperationNone;
}
- (NSDragOperation)draggingUpdated:(id<NSDraggingInfo>)info {
    return [self draggingEntered:info];
}
- (void)draggingExited:(id<NSDraggingInfo>)info { [self highlight:NO]; }
- (void)draggingEnded:(id<NSDraggingInfo>)info { [self highlight:NO]; }
- (BOOL)prepareForDragOperation:(id<NSDraggingInfo>)info {
    return [self draggingEntered:info] == NSDragOperationCopy;
}
- (BOOL)performDragOperation:(id<NSDraggingInfo>)info {
    [self highlight:NO];
    if ([info.draggingSource isKindOfClass:BCDropView.class] ||
        !(info.draggingSourceOperationMask & NSDragOperationCopy)) return NO;
    NSArray *paths = BCIngestDrop(info.draggingPasteboard);
    if (!paths.count) return NO;
    BCReceiveFiles(paths);
    [self.icon pulse];
    return YES;
}
@end

// One vector master for the floating drop, header and Blood drop zone.
static void paintDrop(void) {
    NSBezierPath *path = [NSBezierPath bezierPath];
    [path moveToPoint:NSMakePoint(38,69)];
    [path curveToPoint:NSMakePoint(14,32) controlPoint1:NSMakePoint(33,58) controlPoint2:NSMakePoint(14,47)];
    [path curveToPoint:NSMakePoint(62,32) controlPoint1:NSMakePoint(14,0) controlPoint2:NSMakePoint(62,0)];
    [path curveToPoint:NSMakePoint(38,69) controlPoint1:NSMakePoint(62,47) controlPoint2:NSMakePoint(43,58)];
    NSColor *light = [NSColor colorWithSRGBRed:1 green:0.23 blue:0.33 alpha:1];
    NSColor *dark = [NSColor colorWithSRGBRed:0.54 green:0.004 blue:0.085 alpha:1];
    NSGradient *gloss = [[NSGradient alloc] initWithColors:@[light, rose(), dark, rose()]];
    [gloss drawInBezierPath:path relativeCenterPosition:NSMakePoint(-0.4,0.22)];
    [light setStroke];
    [path stroke];
    NSBezierPath *shine = [NSBezierPath bezierPath];
    [shine moveToPoint:NSMakePoint(20,33)];
    [shine curveToPoint:NSMakePoint(32,54) controlPoint1:NSMakePoint(21,40) controlPoint2:NSMakePoint(28,50)];
    shine.lineWidth = 3.4;
    shine.lineCapStyle = NSLineCapStyleRound;
    [NSColor.whiteColor setStroke];
    [shine stroke];
}

uint64_t bc_mark(uint8_t *rgba, uint64_t size) {
    @autoreleasepool {
        const size_t side = 152, length = side*side*4;
        if (!rgba || size != length) return 0;
        CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
        CGContextRef ctx = CGBitmapContextCreate(rgba,side,side,8,side*4,space,
            kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
        CGColorSpaceRelease(space);
        if (!ctx) return 0;
        [NSGraphicsContext saveGraphicsState];
        NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithCGContext:ctx flipped:NO];
        CGContextScaleCTM(ctx,2,2);
        paintDrop();
        [NSGraphicsContext restoreGraphicsState];
        CGContextRelease(ctx);
        return length;
    }
}

@implementation BCDropView
- (instancetype)initWithFrame:(NSRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.wantsLayer = YES;
        self.spinner = [CAShapeLayer layer];
        self.spinner.fillColor = nil;
        self.spinner.strokeColor = rose().CGColor;
        self.spinner.lineCap = kCALineCapRound;
        self.spinner.lineWidth = 2.5;
        self.spinner.strokeEnd = 0.72;
        self.spinner.hidden = YES;
        [self.layer addSublayer:self.spinner];
        [self setAccessibilityElement:YES];
        [self setAccessibilityRole:NSAccessibilityButtonRole];
    }
    return self;
}
- (void)layout {
    [super layout];
    NSRect r = self.bounds;
    CGFloat d = MIN(r.size.width,r.size.height) - 5;
    self.spinner.frame = NSMakeRect(NSMidX(r)-d/2,NSMidY(r)-d/2,d,d);
    CGPathRef circle = CGPathCreateWithEllipseInRect(self.spinner.bounds, NULL);
    self.spinner.path = circle;
    CGPathRelease(circle);
}
- (void)refresh {
    self.needsDisplay = YES;
    self.spinner.hidden = !self.busy;
    self.toolTip = self.ready.count ? @"Drag files to share · Option-drag to move" :
        (self.compact ? @"Click for tray · Drag to move" : @"Collapse to floating drop");
    self.accessibilityLabel = self.compact ? @"Open BloodyClipper" : @"Collapse BloodyClipper";
    self.accessibilityHelp = self.toolTip;
    self.accessibilityValue = [NSString stringWithFormat:@"%ld items, %lu ready%@",
        (long)self.count, (unsigned long)self.ready.count, self.busy ? @", compressing" : @""];
    if (reduceMotion() || !self.busy || !self.window.isVisible) {
        [self.spinner removeAnimationForKey:@"work"];
        if (reduceMotion()) [self.layer removeAnimationForKey:@"pulse"];
    } else if (![self.spinner animationForKey:@"work"]) {
        CABasicAnimation *spin = [CABasicAnimation animationWithKeyPath:@"transform.rotation"];
        spin.fromValue = @0;
        spin.toValue = @(-2*M_PI);
        spin.duration = 1.05;
        spin.repeatCount = HUGE_VALF;
        [self.spinner addAnimation:spin forKey:@"work"];
    }
}
- (void)pulse {
    if (reduceMotion() || !self.window.isVisible) return;
    CAKeyframeAnimation *a = [CAKeyframeAnimation animationWithKeyPath:@"transform.scale"];
    a.values = @[@1, @0.93, @1.06, @0.985, @1];
    a.duration = 0.38;
    [self.layer addAnimation:a forKey:@"pulse"];
}
- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (self.tracking) [self removeTrackingArea:self.tracking];
    self.tracking = [[NSTrackingArea alloc] initWithRect:NSZeroRect
        options:NSTrackingInVisibleRect|NSTrackingMouseEnteredAndExited|NSTrackingActiveAlways
        owner:self userInfo:nil];
    [self addTrackingArea:self.tracking];
}
- (void)mouseEntered:(NSEvent *)event { [self pulse]; }
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
- (BOOL)mouseDownCanMoveWindow { return NO; }
- (BOOL)accessibilityPerformPress {
    if (self.exportHandle) return NO;
    if (self.compact) [controller show:self]; else BCCompact();
    return YES;
}
- (void)mouseDown:(NSEvent *)event {
    self.pressed = YES;
    self.moved = NO;
    self.offset = event.locationInWindow;
    self.downScreen = [self.window convertPointToScreen:self.offset];
    // Mouse-down freezes both the operation and the list of files.
    self.held = (!self.exportHandle && (event.modifierFlags & NSEventModifierFlagOption)) ? nil : self.ready;
}
- (void)mouseDragged:(NSEvent *)event {
    if (!self.pressed) return;
    NSPoint mouse = NSEvent.mouseLocation;
    if (!self.moved && hypot(mouse.x-self.downScreen.x, mouse.y-self.downScreen.y)<3) return;
    self.moved = YES;
    if (self.held.count) {
        self.pressed = NO;
        NSArray *items = dragItems(self.held, [self convertPoint:event.locationInWindow fromView:nil]);
        if (!items.count) { self.held = nil; NSBeep(); return; }
        NSDraggingSession *session = [self beginDraggingSessionWithItems:items event:event source:self];
        session.draggingFormation = NSDraggingFormationPile;
        session.animatesToStartingPositionsOnCancelOrFail = YES;
    } else {
        if (self.exportHandle) return;
        [self.window setFrameOrigin:NSMakePoint(mouse.x-self.offset.x,mouse.y-self.offset.y)];
    }
}
- (void)mouseUp:(NSEvent *)event {
    if (!self.pressed) return;
    self.pressed = NO;
    self.held = nil;
    if (!self.moved) [self accessibilityPerformPress];
}
- (NSDragOperation)draggingSession:(NSDraggingSession *)session
    sourceOperationMaskForDraggingContext:(NSDraggingContext)context {
    return context == NSDraggingContextOutsideApplication ? NSDragOperationCopy : NSDragOperationNone;
}
- (void)draggingSession:(NSDraggingSession *)session endedAtPoint:(NSPoint)point
    operation:(NSDragOperation)operation {
    NSArray *sent = self.held;
    self.held = nil;
    if (operation == NSDragOperationCopy && sent.count) BCShared(sent);
    [self pulse];
}
- (void)resetCursorRects {
    [self addCursorRect:self.bounds cursor:self.exportHandle || self.ready.count ? NSCursor.openHandCursor : NSCursor.pointingHandCursor];
}
- (void)drawRect:(NSRect)dirty {
    if (self.exportHandle) return;
    [NSGraphicsContext saveGraphicsState];
    NSAffineTransform *scale = [NSAffineTransform transform];
    CGFloat factor = MIN(NSWidth(self.bounds), NSHeight(self.bounds)) / 76.0;
    [scale translateXBy:NSMidX(self.bounds)-38*factor yBy:NSMidY(self.bounds)-38*factor];
    [scale scaleBy:factor];
    [scale concat];
    paintDrop();
    if (self.activeDrop || self.ready.count) {
        NSBezierPath *mark = [NSBezierPath bezierPath];
        if (self.activeDrop) {
            [mark moveToPoint:NSMakePoint(38,20)]; [mark lineToPoint:NSMakePoint(38,40)];
            [mark moveToPoint:NSMakePoint(28,30)]; [mark lineToPoint:NSMakePoint(48,30)];
        } else {
            [mark moveToPoint:NSMakePoint(28,31)]; [mark lineToPoint:NSMakePoint(35,24)];
            [mark lineToPoint:NSMakePoint(48,38)];
        }
        mark.lineWidth = 4.5;
        mark.lineCapStyle = NSLineCapStyleRound;
        mark.lineJoinStyle = NSLineJoinStyleRound;
        [mark stroke];
    }
    if (self.compact && self.count > 0) {
        NSString *label = self.count > 99 ? @"99+" : @(self.count).stringValue;
        NSBezierPath *badge = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(48,47,26,26)];
        [NSColor.whiteColor setFill]; [badge fill];
        [rose() setStroke]; badge.lineWidth = 1.5; [badge stroke];
        NSDictionary *attr = @{ NSFontAttributeName:[NSFont boldSystemFontOfSize:self.count>99 ? 11 : 14],
                                NSForegroundColorAttributeName:rose() };
        NSSize size = [label sizeWithAttributes:attr];
        [label drawAtPoint:NSMakePoint(61-size.width/2,60-size.height/2) withAttributes:attr];
    }
    [NSGraphicsContext restoreGraphicsState];
}
@end

// Clamp to the current screen's usable area, including secondary displays with
// negative origins. The window server owns tracking, no animation timer polls.
static NSPoint fit(NSPoint origin, NSSize size, NSRect usable) {
    return NSMakePoint(MAX(NSMinX(usable), MIN(origin.x,NSMaxX(usable)-size.width)),
                       MAX(NSMinY(usable), MIN(origin.y,NSMaxY(usable)-size.height)));
}

@implementation BCDropController
- (void)show:(id)sender {
    if (!self.tray || NSApp.modalWindow) return;
    if (self.bubble.visible) {
        NSRect old = self.bubble.frame;
        NSSize size = self.tray.frame.size;
        NSPoint anchor = NSMakePoint(NSMaxX(old)-size.width,NSMaxY(old)-size.height);
        NSRect visible = (self.bubble.screen ?: NSScreen.mainScreen).visibleFrame;
        [self.tray setFrameOrigin:fit(anchor,size,visible)];
    }
    [self.bubble orderOut:nil];
    [NSApp unhide:self];
    if (self.tray.miniaturized) [self.tray deminiaturize:self];
    [self.tray makeKeyAndOrderFront:nil];
    [NSApp activate];
    [self refresh:nil];
}
- (void)mini:(id)sender {
    if (!self.tray || self.tray.attachedSheet || NSApp.modalWindow) return;
    if (self.bubble.visible && !self.tray.visible) {
        [self.bubble orderFrontRegardless];
        [self.drop pulse];
        return;
    }
    if (self.tray.styleMask & NSWindowStyleMaskFullScreen) return;
    NSRect anchor = self.tray.frame;
    NSPoint pos = NSMakePoint(NSMaxX(anchor)-76,NSMaxY(anchor)-76);
    if (!self.tray.visible && self.hasPosition) pos = self.bubble.frame.origin;
    NSScreen *screen = self.tray.visible ? self.tray.screen : self.bubble.screen;
    [self.bubble setFrameOrigin:fit(pos,self.bubble.frame.size,(screen ?: NSScreen.mainScreen).visibleFrame)];
    self.hasPosition = YES;
    [self.tray orderOut:nil];
    [NSApp unhide:self];
    [self.bubble orderFrontRegardless];
    [self refresh:nil];
    [self.drop pulse];
}
- (void)hide:(id)sender {
    if (NSApp.modalWindow || self.tray.attachedSheet) return;
    [self.bubble orderOut:nil];
    [self.tray orderOut:nil];
    [self refresh:nil];
}
- (void)refresh:(NSNotification *)note {
    [self.grip refresh];
    [self.drop refresh];
}
- (void)installControls:(NSView *)root {
    // The Blood panel has no title bar. Keep real AppKit buttons on the
    // same 27 pt centerline as the tray title, plus, paste and settings.
    NSWindowStyleMask mask = NSWindowStyleMaskTitled|NSWindowStyleMaskClosable|NSWindowStyleMaskMiniaturizable;
    NSButton *red = [NSWindow standardWindowButton:NSWindowCloseButton forStyleMask:mask];
    NSButton *yellow = [NSWindow standardWindowButton:NSWindowMiniaturizeButton forStyleMask:mask];
    CGFloat center = root.flipped ? 27 : NSHeight(root.bounds)-27;
    NSAutoresizingMaskOptions pin = NSViewMaxXMargin | (root.flipped ? NSViewMaxYMargin : NSViewMinYMargin);
    CGFloat x = 26;
    for (NSButton *button in @[red,yellow]) {
        [button setFrameOrigin:NSMakePoint(x-NSWidth(button.frame)/2,center-NSHeight(button.frame)/2)];
        button.autoresizingMask = pin;
        button.enabled = YES;
        [root addSubview:button positioned:NSWindowAbove relativeTo:nil];
        x += 23;
    }
    BCMoveArea *title = [[BCMoveArea alloc] initWithFrame:NSMakeRect(97,center-24,197,48)];
    title.autoresizingMask = pin;
    [root addSubview:title positioned:NSWindowAbove relativeTo:nil];
    self.grip = [[BCDropView alloc] initWithFrame:NSMakeRect(65,center-15,28,30)];
    self.grip.autoresizingMask = pin;
    // Blood draws the footer. This transparent sibling handles only native
    // file drags. It follows the bottom edge as the list grows and shrinks.
    self.handle = [[BCDropView alloc] initWithFrame:NSMakeRect(233,root.flipped ? NSHeight(root.bounds)-60.5 : 27.5,130,33)];
    self.handle.autoresizingMask = NSViewMaxXMargin | (root.flipped ? NSViewMinYMargin : NSViewMaxYMargin);
    self.handle.exportHandle = YES;
    self.handle.hidden = YES;
    self.handle.toolTip = @"Drag the selected files to another app";
    self.handle.accessibilityLabel = self.handle.toolTip;
    [root addSubview:self.handle positioned:NSWindowAbove relativeTo:nil];
    [root addSubview:self.grip positioned:NSWindowAbove relativeTo:nil];
    yellow.target = self;
    yellow.action = @selector(mini:);
    yellow.toolTip = @"Collapse to floating drop";
    red.target = self;
    red.action = @selector(hide:);
    red.toolTip = @"Hide to menu bar";
}
- (void)install:(NSWindow *)window {
    self.tray = window;
    NSView *root = window.contentView;
    window.backgroundColor = NSColor.clearColor;
    window.opaque = NO;
    window.hasShadow = YES;
    window.hidesOnDeactivate = NO;
    root.wantsLayer = YES;
    root.layer.cornerRadius = 21;
    root.layer.masksToBounds = YES;
    [self installControls:root];
    self.receiver = [BCReceiver new];
    self.receiver.downstream = window.delegate;
    self.receiver.icon = self.grip;
    window.delegate = self.receiver;
    [window registerForDraggedTypes:dropTypes()];
    CALayer *outline = [CALayer layer];
    outline.frame = root.bounds;
    outline.autoresizingMask = kCALayerWidthSizable|kCALayerHeightSizable;
    outline.borderWidth = 3;
    outline.cornerRadius = 21;
    outline.zPosition = 500;
    outline.borderColor = rose().CGColor;
    outline.hidden = YES;
    [root.layer addSublayer:outline];
    self.receiver.outline = outline;
    for (NSMenuItem *item in NSApp.windowsMenu.itemArray) {
        if (item.action == @selector(performMiniaturize:)) {
            item.target = self;
            item.action = @selector(mini:);
        } else if (item.action == @selector(performClose:)) {
            item.target = self;
            item.action = @selector(hide:);
        }
    }
    self.bubble = [[NSPanel alloc] initWithContentRect:NSMakeRect(0,0,76,76)
        styleMask:NSWindowStyleMaskBorderless|NSWindowStyleMaskNonactivatingPanel
        backing:NSBackingStoreBuffered defer:YES];
    self.bubble.level = NSFloatingWindowLevel;
    self.bubble.opaque = NO;
    self.bubble.backgroundColor = NSColor.clearColor;
    self.bubble.hidesOnDeactivate = NO;
    self.bubble.hasShadow = NO;
    self.bubble.releasedWhenClosed = NO;
    self.bubble.excludedFromWindowsMenu = YES;
    self.bubble.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces |
        NSWindowCollectionBehaviorFullScreenAuxiliary | NSWindowCollectionBehaviorIgnoresCycle;
    self.drop = [[BCDropView alloc] initWithFrame:NSMakeRect(0,0,76,76)];
    self.drop.compact = YES;
    self.bubble.contentView = self.drop;
    self.bubbleReceiver = [BCReceiver new];
    self.bubbleReceiver.icon = self.drop;
    self.bubble.delegate = self.bubbleReceiver;
    [self.bubble registerForDraggedTypes:dropTypes()];

    self.status = [NSStatusBar.systemStatusBar statusItemWithLength:NSSquareStatusItemLength];
    self.status.button.image = [NSImage imageWithSystemSymbolName:@"drop.fill"
        accessibilityDescription:@"BloodyClipper"];
    self.status.button.toolTip = @"BloodyClipper";
    NSMenu *menu = [[NSMenu alloc] initWithTitle:@"BloodyClipper"];
    [menu addItemWithTitle:@"Open BloodyClipper" action:@selector(show:) keyEquivalent:@""].target = self;
    [menu addItemWithTitle:@"Show Floating Drop" action:@selector(mini:) keyEquivalent:@""].target = self;
    [menu addItemWithTitle:@"Hide" action:@selector(hide:) keyEquivalent:@""].target = self;
    [menu addItem:NSMenuItem.separatorItem];
    [menu addItemWithTitle:@"Quit BloodyClipper" action:@selector(terminate:) keyEquivalent:@"q"].target = NSApp;
    self.status.menu = menu;
    [NSWorkspace.sharedWorkspace.notificationCenter addObserver:self selector:@selector(refresh:)
        name:NSWorkspaceAccessibilityDisplayOptionsDidChangeNotification object:nil];
    [self refresh:nil];
}
@end

void BCInstallDrop(void) {
    if (controller.tray) return;
    for (NSWindow *window in NSApp.windows) {
        if ([window.title isEqualToString:@"BloodyClipper"] && window.contentView) {
            controller = [BCDropController new];
            [controller install:window];
            return;
        }
    }
}
void BCCompact(void) { [controller mini:nil]; }
void BCHide(void) { [controller hide:nil]; }
void BCUpdateDrop(NSArray<NSString *> *readyPaths, NSInteger count, BOOL busy, BOOL showHandle) {
    if (!controller.tray) return;
    controller.handle.hidden = !readyPaths.count || !showHandle;
    if (controller.drop.count == count && controller.drop.busy == busy &&
        [controller.drop.ready isEqualToArray:readyPaths]) return;
    controller.handle.ready = readyPaths;
    BOOL incoming = count > controller.drop.count;
    for (BCDropView *view in @[controller.drop,controller.grip]) {
        view.ready = readyPaths;
        view.count = count;
        view.busy = busy;
        [view refresh];
        if (incoming) [view pulse];
    }
}
