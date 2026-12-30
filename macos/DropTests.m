// clang -fobjc-arc -framework AppKit -framework QuartzCore -DBC_DROP_TESTS macos/DropTests.m -o build/check-drop
// No real windows, system clipboard access, desktop events or file uploads.
#ifdef BC_DROP_TESTS
#import "Drop.m"
#import <assert.h>

static NSArray *received;
static NSArray *shared;
void BCReceiveFiles(NSArray<NSString *> *paths) { received = paths; }
void BCShared(NSArray<NSString *> *paths) { shared = paths; }
NSArray<NSString *> *BCIngestDrop(NSPasteboard *board) {
    return [board.types containsObject:NSPasteboardTypeFileURL] ? @[@"/mock/a.png"] : @[];
}

@interface BCFakeDrag : NSObject
@property NSDragOperation draggingSourceOperationMask;
@property(strong) id draggingSource;
@property(strong) NSPasteboard *draggingPasteboard;
@end
@implementation BCFakeDrag
@end

@interface BCFakeDelegate : NSObject <NSWindowDelegate>
@property BOOL asked;
@end
@implementation BCFakeDelegate
- (BOOL)windowShouldClose:(NSWindow *)sender { self.asked = YES; return NO; }
@end

int main(void) {
    @autoreleasepool {
        NSView *root = [[NSView alloc] initWithFrame:NSMakeRect(0,0,458,304)];
        BCDropController *tray = [BCDropController new];
        [tray installControls:root];
        assert(root.subviews.count == 5);
        NSButton *close = (NSButton *)root.subviews[0];
        NSButton *mini = (NSButton *)root.subviews[1];
        assert(close.action == @selector(hide:) && mini.action == @selector(mini:));
        assert(NSMidX(close.frame)==26 && NSMidX(mini.frame)==49);
        tray.handle.hidden = NO;
        for (NSNumber *h in @[@281,@411,@541,@304]) {
            [root setFrameSize:NSMakeSize(458,h.doubleValue)];
            assert(fabs(NSMidY(close.frame)-(h.doubleValue-27)) <= 0.5);
            assert(fabs(NSMidY(mini.frame)-NSMidY(close.frame)) <= 0.5);
            assert(fabs(NSMidY(tray.grip.frame)-NSMidY(close.frame)) <= 0.5);
            assert(NSMidX(tray.grip.frame)==79);
            assert(fabs(NSMidY(tray.handle.frame)-44) <= 0.5);
            assert([root hitTest:NSMakePoint(300,44)] == tray.handle);
            assert([root hitTest:NSMakePoint(407,44)] != tray.handle);
        }
        // Preserve reachability of the Blood delegate's existing methods.
        BCFakeDelegate *original = [BCFakeDelegate new];
        BCReceiver *receiver = [BCReceiver new];
        receiver.downstream = original;
        assert([receiver respondsToSelector:@selector(windowShouldClose:)]);
        assert(![(id<NSWindowDelegate>)receiver windowShouldClose:(id)original]);
        assert(original.asked);

        NSPoint clamped = fit(NSMakePoint(42,-120), NSMakeSize(76,76), NSMakeRect(-1920,40,1920,1000));
        assert(clamped.x == -76 && clamped.y == 40);
        assert(dragItems(@[@"relative.jpg"], NSZeroPoint) == nil);
        assert(dragItems(@[@"/"], NSZeroPoint) == nil);
        NSArray<NSDraggingItem *> *items = dragItems(@[@"/usr/bin/true"], NSZeroPoint);
        assert(items.count == 1);
        NSPasteboardItem *item = [items.firstObject item];
        assert([item.types isEqualToArray:@[NSPasteboardTypeFileURL]]);
        assert([item stringForType:NSPasteboardTypeString] == nil);
        assert([[[NSURL URLWithString:[item stringForType:NSPasteboardTypeFileURL]] path] isEqual:@"/usr/bin/true"]);

        BCDropView *source = [[BCDropView alloc] initWithFrame:NSMakeRect(0,0,76,76)];
        receiver.icon = source;
        NSArray *batch = @[@"/mock/a.jpg",@"/mock/b.mp4"];
        source.held = batch;
        source.ready = @[@"/mock/later.pdf"];
        [source draggingSession:(id)original endedAtPoint:NSZeroPoint operation:NSDragOperationNone];
        assert(!shared && !source.held);
        source.held = batch;
        [source draggingSession:(id)original endedAtPoint:NSZeroPoint operation:NSDragOperationCopy];
        assert([shared isEqual:batch]);
        assert([source draggingSession:(id)original sourceOperationMaskForDraggingContext:NSDraggingContextOutsideApplication] == NSDragOperationCopy);
        assert([source draggingSession:(id)original sourceOperationMaskForDraggingContext:NSDraggingContextWithinApplication] == NSDragOperationNone);

        BCFakeDrag *event = [BCFakeDrag new];
        id<NSDraggingInfo> info = (id)event;
        NSPasteboard *pb = [NSPasteboard pasteboardWithUniqueName];
        event.draggingPasteboard = pb;
        event.draggingSourceOperationMask = NSDragOperationCopy;
        [pb setString:@"text" forType:NSPasteboardTypeString];
        assert([receiver draggingEntered:info] == NSDragOperationNone);
        [pb clearContents];
        [pb setString:@"file:///mock/a.png" forType:NSPasteboardTypeFileURL];
        event.draggingSource = source;
        assert([receiver draggingEntered:info] == NSDragOperationNone);
        assert(![receiver performDragOperation:info] && !received);
        event.draggingSource = nil;
        event.draggingSourceOperationMask = NSDragOperationMove;
        assert([receiver draggingEntered:info] == NSDragOperationNone);
        event.draggingSourceOperationMask = NSDragOperationCopy;
        assert([receiver draggingEntered:info] == NSDragOperationCopy);
        assert(source.activeDrop);
        assert([receiver performDragOperation:info]);
        assert(!source.activeDrop && [received isEqual:@[@"/mock/a.png"]]);
        [pb releaseGlobally];
        puts("Drop checks passed.");
    }
}
#endif
