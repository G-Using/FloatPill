// Tweak.xm —— 钩住系统通知横幅分发入口
//
// iOS 15 ~ 17 上「横幅弹出」的入口不止一个，不同小版本会换：
//   SBNotificationBannerDestination -postNotificationRequest:
//   SBNotificationBannerDestination -_presentBannerForNotificationRequest:
//   NCNotificationDispatcher -_queueNotificationRequest:
// 所以这里把三条路都写成 %group，运行时探测哪个存在就 %init 哪个。
// 同一条通知被两个入口各喂一次时，FPCore 里的 notificationIdentifier 去重会拦住。

#import "FPCompat.h"

@interface SBNotificationBannerDestination : NSObject
- (void)postNotificationRequest:(id)request;
- (void)_presentBannerForNotificationRequest:(id)request;
- (void)_test_dismissNotificationRequest:(id)request;
@end

@interface NCNotificationDispatcher : NSObject
- (void)_queueNotificationRequest:(id)request;
@end

// 返回 YES = 用户在面板里关了「保留系统横幅」，要把系统横幅吞掉
static BOOL FPConsume(id request) {
    BOOL swallow = NO;
    @try {
        swallow = FPHandleNotificationRequest(request);
    } @catch (NSException *exception) {
        swallow = NO;
    }
    return swallow;
}

%group FPPostGroup
%hook SBNotificationBannerDestination

- (void)postNotificationRequest:(id)request {
    if (FPConsume(request)) {
        // 吞掉横幅时必须把 destination 的内部状态复位，否则后续通知只会显示第一条
        if ([self respondsToSelector:@selector(_test_dismissNotificationRequest:)]) {
            [self _test_dismissNotificationRequest:request];
        }
        return;
    }
    %orig;
}

%end
%end

%group FPPresentGroup
%hook SBNotificationBannerDestination

- (void)_presentBannerForNotificationRequest:(id)request {
    if (FPConsume(request)) {
        if ([self respondsToSelector:@selector(_test_dismissNotificationRequest:)]) {
            [self _test_dismissNotificationRequest:request];
        }
        return;
    }
    %orig;
}

%end
%end

%group FPDispatchGroup
%hook NCNotificationDispatcher

- (void)_queueNotificationRequest:(id)request {
    // 这一层是分发器，不能在这里吞，只是搭个耳报神
    FPConsume(request);
    %orig;
}

%end
%end

%ctor {
    // 救砖开关：用 Filza 建了这个文件，插件整体不生效
    if ([[NSFileManager defaultManager] fileExistsAtPath:@"/var/mobile/floatpill_disable"]) {
        return;
    }

    FPSetupCore();

    Class destination = NSClassFromString(@"SBNotificationBannerDestination");
    if (destination && [destination instancesRespondToSelector:NSSelectorFromString(@"postNotificationRequest:")]) {
        %init(FPPostGroup);
        return;
    }
    if (destination && [destination instancesRespondToSelector:NSSelectorFromString(@"_presentBannerForNotificationRequest:")]) {
        %init(FPPresentGroup);
        return;
    }
    Class dispatcher = NSClassFromString(@"NCNotificationDispatcher");
    if (dispatcher && [dispatcher instancesRespondToSelector:NSSelectorFromString(@"_queueNotificationRequest:")]) {
        %init(FPDispatchGroup);
    }
}
