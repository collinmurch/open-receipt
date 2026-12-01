// Sets an iPhone Duo simulator's hinge angle and device orientation. `make posture` builds it and
// runs it inside the simulator with `simctl spawn`.
//
//   device-state hinge <degrees>              0 closed, 90 half open, 180 flat
//   device-state orientation <orientation>    portrait | pud | landscape-left | landscape-right
//   device-state angle                        prints the hinge angle
//
// DeviceHub's hinge slider and orientation picker post a vendor-defined HID event (usage page
// 0xFF61, usage 0x5B) whose payload is a binary-serialized dictionary, and locationd turns it into
// a hinge angle or a device orientation. The approach comes from https://github.com/skarol/duoctl.

#import <Foundation/Foundation.h>
#import <mach/mach_time.h>

typedef struct __IOHIDEvent *IOHIDEventRef;
typedef struct __IOHIDEventSystemClient *IOHIDEventSystemClientRef;

extern IOHIDEventSystemClientRef IOHIDEventSystemClientCreateWithType(CFAllocatorRef, int, CFDictionaryRef);
extern void IOHIDEventSystemClientDispatchEvent(IOHIDEventSystemClientRef, IOHIDEventRef);
extern CFDataRef IOCFSerialize(CFTypeRef, CFOptionFlags);
extern IOHIDEventRef IOHIDEventCreateVendorDefinedEvent(CFAllocatorRef, uint64_t, uint32_t usagePage, uint32_t usage,
    uint32_t version, const uint8_t *data, CFIndex length, uint32_t options);

@interface CMAngle : NSObject
- (float)angleDegrees;
@end

@interface CMAngleManager : NSObject
+ (BOOL)isAvailable;
- (void)startAngleUpdatesToQueue:(NSOperationQueue *)queue handler:(void (^)(CMAngle *angle))handler;
- (void)stopAngleUpdates;
@end

static void post(IOHIDEventSystemClientRef client, NSString *source, NSString *type, id value) {
    // The provider's name differs between CoreSimulator versions. Each event carries an absolute
    // value, so posting under both is harmless.
    for (NSString *provider in @[ @"com.apple.Virtualization.VirtualMachines", @"com.apple.Virtualization" ]) {
        NSDictionary *payload = @{ @"provider": provider, @"source": source, @"type": type, @"value": value };
        NSData *data = CFBridgingRelease(IOCFSerialize((__bridge CFTypeRef)payload, 1));
        IOHIDEventRef event = IOHIDEventCreateVendorDefinedEvent(
            NULL, mach_absolute_time(), 0xFF61, 0x5B, 0, data.bytes, (CFIndex)data.length, 0);
        IOHIDEventSystemClientDispatchEvent(client, event);
        CFRelease(event);
    }
}

/// The hinge angle CoreMotion reports, the one UIHinge reads, or -1 when it can't be read.
static double currentHingeAngle(void) {
    Class managerClass = NSClassFromString(@"CMAngleManager");
    if (!managerClass || ![managerClass isAvailable]) return -1;
    CMAngleManager *manager = [[managerClass alloc] init];
    __block double angle = -1;
    [manager startAngleUpdatesToQueue:[NSOperationQueue new] handler:^(CMAngle *update) {
        angle = update.angleDegrees;
        CFRunLoopStop(CFRunLoopGetMain());
    }];
    CFRunLoopRunInMode(kCFRunLoopDefaultMode, 2, false);
    [manager stopAngleUpdates];
    return angle;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc == 2 && strcmp(argv[1], "angle") == 0) {
            double angle = currentHingeAngle();
            if (angle < 0) {
                fprintf(stderr, "device-state: this simulator reports no hinge\n");
                return 1;
            }
            printf("%.0f\n", angle);
            return 0;
        }
        if (argc != 3) {
            fprintf(stderr, "usage: device-state hinge <degrees> | orientation <orientation> | angle\n");
            return 64;
        }
        NSString *command = @(argv[1]);
        IOHIDEventSystemClientRef client = IOHIDEventSystemClientCreateWithType(NULL, 4, NULL);
        if (!client) {
            fprintf(stderr, "device-state: couldn't create a HID event client\n");
            return 1;
        }
        if ([command isEqualToString:@"hinge"]) {
            double target = fmin(fmax(atof(argv[2]), 0), 180);
            double start = currentHingeAngle();
            if (start < 0) start = target;
            // The simulator stops switching screens after the hinge jumps straight between closed and
            // open, so sweep it the way DeviceHub's slider does.
            int steps = 30;
            for (int step = 1; step <= steps; step++) {
                double t = (double)step / steps;
                post(client, @"hinge-slider-control", @"range", @(start + (target - start) * t * t * (3 - 2 * t)));
                usleep(1000000 / 60);
            }
        } else if ([command isEqualToString:@"orientation"]) {
            post(client, @"orientation-picker-control", @"enum", @(argv[2]));
        } else {
            fprintf(stderr, "device-state: unknown command %s\n", argv[1]);
            return 64;
        }
        // Delivery is asynchronous, and exiting at once can drop the last event.
        usleep(100000);
        CFRelease(client);
        return 0;
    }
}
