// Throwaway: a virtual display, 2x and 120 Hz if the machine allows it. Runs until it is stopped.
// The classes are private, so they are looked up by name and never linked.
#import <Cocoa/Cocoa.h>

@protocol BenchMode
- (id)initWithWidth:(NSUInteger)width height:(NSUInteger)height refreshRate:(double)rate;
@end
@protocol BenchDisplay
- (id)initWithDescriptor:(id)descriptor;
- (BOOL)applySettings:(id)settings;
@end

int main(void) {
  @autoreleasepool {
    id about = [NSClassFromString(@"CGVirtualDisplayDescriptor") new];
    if (!about) {
      printf("BENCH no virtual displays here\n");
      return 1;
    }
    [about setValue:dispatch_get_main_queue() forKey:@"queue"];
    [about setValue:@"Bench" forKey:@"name"];
    [about setValue:@2048 forKey:@"maxPixelsWide"];
    [about setValue:@1536 forKey:@"maxPixelsHigh"];
    [about setValue:[NSValue valueWithSize:NSMakeSize(260, 195)] forKey:@"sizeInMillimeters"];
    [about setValue:@0x1234 forKey:@"vendorID"];
    [about setValue:@1 forKey:@"productID"];
    [about setValue:@1 forKey:@"serialNum"];
    id display =
        [(id<BenchDisplay>)[NSClassFromString(@"CGVirtualDisplay") alloc] initWithDescriptor:about];
    id settings = [NSClassFromString(@"CGVirtualDisplaySettings") new];
    [settings setValue:@1 forKey:@"hiDPI"];
    Class mode = NSClassFromString(@"CGVirtualDisplayMode");
    NSMutableArray *modes = [NSMutableArray array];
    for (NSNumber *rate in @[ @120, @60 ]) {
      id one = [(id<BenchMode>)[mode alloc] initWithWidth:1024
                                                   height:768
                                              refreshRate:rate.doubleValue];
      if (one) [modes addObject:one];
    }
    [settings setValue:modes forKey:@"modes"];
    BOOL applied = display && [(id<BenchDisplay>)display applySettings:settings];
    printf("BENCH virtual display applied %d\n", applied);
    fflush(stdout);
    if (!applied) return 1;
    [[NSRunLoop mainRunLoop] run];
  }
  return 0;
}
