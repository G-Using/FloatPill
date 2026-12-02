// FPCore.m —— 偏好读取 / 通知抓取 / 跨进程通知
#import "FPCompat.h"

#pragma mark - 偏好

NSUserDefaults *FPDefaults(void) {
    static NSUserDefaults *defaults = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        defaults = [[NSUserDefaults alloc] initWithSuiteName:FP_DOMAIN];
    });
    return defaults;
}

BOOL FPBool(NSString *key, BOOL fallback) {
    NSUserDefaults *defaults = FPDefaults();
    if ([defaults objectForKey:key] == nil) {
        return fallback;
    }
    return [defaults boolForKey:key];
}

double FPDouble(NSString *key, double fallback) {
    NSUserDefaults *defaults = FPDefaults();
    if ([defaults objectForKey:key] == nil) {
        return fallback;
    }
    return [defaults doubleForKey:key];
}

BOOL FPIsAppEnabled(NSString *bundleID) {
    if (bundleID.length == 0) {
        return NO;
    }
    NSString *key = [@"app_" stringByAppendingString:bundleID];
    NSUserDefaults *defaults = FPDefaults();
    if ([defaults objectForKey:key] != nil) {
        return [defaults boolForKey:key];
    }
    // 没有任何配置时，默认只放行微信 / QQ
    static NSSet *builtin = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        builtin = [NSSet setWithObjects:@"com.tencent.xin", @"com.tencent.mqq", nil];
    });
    return [builtin containsObject:bundleID];
}

void FPPostDarwin(const char *name) {
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                         (__bridge CFStringRef)[NSString stringWithUTF8String:name],
                                         NULL, NULL, true);
}

void FPWriteDiag(NSString *key, NSString *value) {
    if (value.length == 0) {
        return;
    }
    NSUserDefaults *defaults = FPDefaults();
    NSString *existing = [defaults stringForKey:key];
    if ([existing isEqualToString:value]) {
        return;   // 内容没变就不落盘，避免每条通知都同步写磁盘
    }
    [defaults setObject:value forKey:key];
    [defaults synchronize];
}

#pragma mark - 通知解析

static id FPSafeValue(id object, NSString *key) {
    if (!object) {
        return nil;
    }
    id value = nil;
    @try {
        value = [object valueForKey:key];
    } @catch (NSException *exception) {
        value = nil;
    }
    return value;
}

static NSString *FPSafeString(id object, NSString *key) {
    id value = FPSafeValue(object, key);
    if ([value isKindOfClass:[NSString class]]) {
        return value;
    }
    if ([value isKindOfClass:[NSNumber class]]) {
        return [value description];
    }
    return nil;
}

// 探针：iOS 各版本的通知横幅入口不止一个，逐个试，命中的那个决定 %init 哪个 %group
NSString *FPNotificationEntryName(void) {
    Class destination = NSClassFromString(@"SBNotificationBannerDestination");
    if (destination) {
        if ([destination instancesRespondToSelector:NSSelectorFromString(@"postNotificationRequest:")]) {
            return @"SBNotificationBannerDestination.postNotificationRequest:";
        }
        if ([destination instancesRespondToSelector:NSSelectorFromString(@"_presentBannerForNotificationRequest:")]) {
            return @"SBNotificationBannerDestination._presentBannerForNotificationRequest:";
        }
    }
    Class dispatcher = NSClassFromString(@"NCNotificationDispatcher");
    if (dispatcher && [dispatcher instancesRespondToSelector:NSSelectorFromString(@"_queueNotificationRequest:")]) {
        return @"NCNotificationDispatcher._queueNotificationRequest:";
    }
    return nil;
}

BOOL FPNotificationEntryExists(void) {
    return FPNotificationEntryName() != nil;
}

// 去重：两个入口同时命中时，同一条通知只做一个胶囊
static NSString *sFPLastNotificationID = nil;
static NSTimeInterval sFPLastNotificationAt = 0;

static BOOL FPDuplicateNotification(id request) {
    NSString *identifier = FPSafeString(request, @"notificationIdentifier");
    if (identifier.length == 0) {
        identifier = FPSafeString(request, @"requestIdentifier");
    }
    if (identifier.length == 0) {
        return NO;
    }
    NSTimeInterval now = CFAbsoluteTimeGetCurrent();
    if ([identifier isEqualToString:sFPLastNotificationID] && (now - sFPLastNotificationAt) < 2.0) {
        return YES;
    }
    sFPLastNotificationID = [identifier copy];
    sFPLastNotificationAt = now;
    return NO;
}

BOOL FPHandleNotificationRequest(id request) {
    if (!request) {
        return NO;
    }
    if (!FPBool(@"enabled", YES)) {
        return NO;
    }
    if (FPDuplicateNotification(request)) {
        return NO;
    }

    NSString *bundleID = FPSafeString(request, @"sectionIdentifier");
    if (bundleID.length == 0) {
        bundleID = FPSafeString(request, @"bundleIdentifier");
    }
    if (!FPIsAppEnabled(bundleID)) {
        return NO;
    }

    id content = FPSafeValue(request, @"content");
    NSString *title = FPSafeString(content, @"title");
    NSString *message = FPSafeString(content, @"message");
    UIImage *icon = FPSafeValue(content, @"icon");
    if (![icon isKindOfClass:[UIImage class]]) {
        icon = nil;
    }
    id action = FPSafeValue(request, @"defaultAction");

    NSString *diagLast = bundleID;
    if (title.length > 0) {
        diagLast = [NSString stringWithFormat:@"%@ · %@", bundleID, title];
        if (message.length > 0 && message.length < 24) {
            diagLast = [diagLast stringByAppendingFormat:@" · %@", message];
        }
    }
    FPWriteDiag(@"diagLast", diagLast);
    FPWriteDiag(@"diagHook", FPNotificationEntryName() ?: @"unknown");

    [[FPPillManager shared] addNotificationForBundle:bundleID icon:icon title:title action:action];

    // keepBanner 默认 YES —— 系统横幅照常显示，胶囊只是额外叠加
    return !FPBool(@"keepBanner", YES);
}

#pragma mark - 启动

static void FPSettingsChangedCallback(CFNotificationCenterRef center,
                                      void *observer,
                                      CFStringRef name,
                                      const void *object,
                                      CFDictionaryRef userInfo) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [[FPPillManager shared] applySettings];
    });
}

static void FPTestCallback(CFNotificationCenterRef center,
                           void *observer,
                           CFStringRef name,
                           const void *object,
                           CFDictionaryRef userInfo) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [[FPPillManager shared] showTestPill];
    });
}

static void FPClearCallback(CFNotificationCenterRef center,
                            void *observer,
                            CFStringRef name,
                            const void *object,
                            CFDictionaryRef userInfo) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [[FPPillManager shared] clearAll];
    });
}

void FPSetupCore(void) {
    // 启动标记：面板「诊断信息」靠它判断 dylib 到底有没有进 SpringBoard
    NSString *entry = FPNotificationEntryName();
    FPWriteDiag(@"diagEntry", entry ?: @"none");
    FPWriteDiag(@"diagBoot", [NSString stringWithFormat:@"v%@ · iOS %@ · 入口=%@",
                              FP_VERSION,
                              [[UIDevice currentDevice] systemVersion],
                              entry ? @"有" : @"无"]);

    CFNotificationCenterRef center = CFNotificationCenterGetDarwinNotifyCenter();
    CFNotificationCenterAddObserver(center, NULL, FPSettingsChangedCallback,
                                    CFSTR(FP_NOTIFY_SETTINGS), NULL,
                                    CFNotificationSuspensionBehaviorDeliverImmediately);
    CFNotificationCenterAddObserver(center, NULL, FPTestCallback,
                                    CFSTR(FP_NOTIFY_TEST), NULL,
                                    CFNotificationSuspensionBehaviorDeliverImmediately);
    CFNotificationCenterAddObserver(center, NULL, FPClearCallback,
                                    CFSTR(FP_NOTIFY_CLEAR), NULL,
                                    CFNotificationSuspensionBehaviorDeliverImmediately);

    // 不能在 dyld 里干活：等 SpringBoard 稳定后再建窗口
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.8 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        [[FPPillManager shared] warmUp];
        // 自检胶囊：respring 后没看到它，就说明 dylib 根本没进 SpringBoard
        [[FPPillManager shared] showBootPill];
    });
}
