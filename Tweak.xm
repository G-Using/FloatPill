// Tweak.xm —— 钩住系统通知横幅分发入口
#import "FPCompat.h"

@interface SBNotificationBannerDestination : NSObject
- (void)postNotificationRequest:(id)request;
- (void)_test_dismissNotificationRequest:(id)request;
@end

%hook SBNotificationBannerDestination

- (void)postNotificationRequest:(id)request {
    BOOL suppressBanner = NO;
    @try {
        suppressBanner = FPHandleNotificationRequest(request);
    } @catch (NSException *exception) {
        suppressBanner = NO;
    }

    if (suppressBanner) {
        // 用户在面板里关掉了「保留系统横幅」：吞掉横幅，但要把 destination 的内部状态复位，
        // 否则后续通知只会显示第一条（NotchBanners 同款处理）。
        if ([self respondsToSelector:@selector(_test_dismissNotificationRequest:)]) {
            [self _test_dismissNotificationRequest:request];
        }
        return;
    }

    %orig;
}

%end

%ctor {
    // 救砖开关：如果用 Filza 建了下面这个文件，插件整体不生效
    if ([[NSFileManager defaultManager] fileExistsAtPath:@"/var/mobile/floatpill_disable"]) {
        return;
    }
    FPSetupCore();
}
