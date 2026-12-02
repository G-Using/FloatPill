// FPRootListController.m —— 设置面板
#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>

#define FP_DOMAIN @"com.gusing.floatpill"
#define FP_NOTIFY_SETTINGS "com.gusing.floatpill/settings"
#define FP_NOTIFY_TEST "com.gusing.floatpill/test"
#define FP_NOTIFY_CLEAR "com.gusing.floatpill/clear"

#pragma mark - Preferences 私有类（不引头文件，手写最小声明）

@interface PSListController : UIViewController
- (NSArray *)specifiers;
- (NSArray *)loadSpecifiersFromPlistName:(NSString *)name target:(id)target;
@end

@interface PSSpecifier : NSObject
- (void)setProperty:(id)value forKey:(NSString *)key;
- (id)propertyForKey:(NSString *)key;
@end

#pragma mark - 工具

static NSUserDefaults *fp_defaults(void) {
    static NSUserDefaults *defaults = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        defaults = [[NSUserDefaults alloc] initWithSuiteName:FP_DOMAIN];
    });
    return defaults;
}

static void fp_notify(const char *name) {
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                         (__bridge CFStringRef)[NSString stringWithUTF8String:name],
                                         NULL, NULL, true);
}

static BOOL fp_appEnabled(NSString *bundleID) {
    if (bundleID.length == 0) {
        return NO;
    }
    NSString *key = [@"app_" stringByAppendingString:bundleID];
    NSUserDefaults *defaults = fp_defaults();
    if ([defaults objectForKey:key] != nil) {
        return [defaults boolForKey:key];
    }
    return [bundleID isEqualToString:@"com.tencent.xin"] || [bundleID isEqualToString:@"com.tencent.mqq"];
}

#pragma mark - 面板

@interface FPRootListController : PSListController
@end

@implementation FPRootListController {
    NSMutableArray *_fpSpecifiers;
    BOOL _fpBuilt;
}

- (NSArray *)specifiers {
    if (!_fpBuilt) {
        _fpBuilt = YES;
        _fpSpecifiers = [NSMutableArray array];
        NSArray *root = [self loadSpecifiersFromPlistName:@"Root" target:self];
        if (root.count > 0) {
            [_fpSpecifiers addObjectsFromArray:root];
        }
        [_fpSpecifiers addObjectsFromArray:[self fp_applicationSpecifiers]];
    }
    return _fpSpecifiers;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"悬浮胶囊";
}

#pragma mark 应用列表

- (NSArray *)fp_applicationSpecifiers {
    NSMutableArray *result = [NSMutableArray array];
    NSArray *applications = [self fp_installedApplications];
    for (NSDictionary *application in applications) {
        NSArray *template = [self loadSpecifiersFromPlistName:@"AppSwitch" target:self];
        PSSpecifier *specifier = template.count > 0 ? template.firstObject : nil;
        if (!specifier) {
            break;
        }
        NSString *bundleID = application[@"id"];
        NSString *name = application[@"name"];
        [specifier setProperty:name forKey:@"label"];
        [specifier setProperty:bundleID forKey:@"fpBundleID"];
        [specifier setProperty:[@"app_" stringByAppendingString:bundleID] forKey:@"key"];
        [specifier setProperty:@(fp_appEnabled(bundleID)) forKey:@"default"];
        [result addObject:specifier];
    }
    return result;
}

- (NSArray *)fp_installedApplications {
    NSMutableArray *result = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    @try {
        Class workspaceClass = NSClassFromString(@"LSApplicationWorkspace");
        if (workspaceClass) {
            id workspace = [workspaceClass performSelector:@selector(defaultWorkspace)];
            NSArray *all = [workspace performSelector:@selector(allApplications)];
            for (id proxy in all) {
                @try {
                    NSString *bundleID = [proxy valueForKey:@"bundleIdentifier"];
                    NSString *localizedName = [proxy valueForKey:@"localizedName"];
                    NSURL *bundleURL = [proxy valueForKey:@"bundleURL"];
                    if (![bundleID isKindOfClass:[NSString class]] || bundleID.length == 0) {
                        continue;
                    }
                    if (![localizedName isKindOfClass:[NSString class]] || localizedName.length == 0) {
                        continue;
                    }
                    if (![bundleURL isKindOfClass:[NSURL class]]) {
                        continue;
                    }
                    // 只要用户自己装的应用，排除系统 App
                    if (![bundleURL.path containsString:@"containers/Bundle/Application"]) {
                        continue;
                    }
                    if ([seen containsObject:bundleID]) {
                        continue;
                    }
                    [seen addObject:bundleID];
                    [result addObject:@{@"id": bundleID, @"name": localizedName}];
                } @catch (NSException *exception) {
                    continue;
                }
            }
        }
    } @catch (NSException *exception) {
    }

    if (result.count == 0) {
        return [self fp_fallbackApplications];
    }

    [result sortUsingComparator:^NSComparisonResult(NSDictionary *left, NSDictionary *right) {
        return [left[@"name"] localizedStandardCompare:right[@"name"]];
    }];
    return result;
}

- (NSArray *)fp_fallbackApplications {
    return @[
        @{@"id": @"com.tencent.xin", @"name": @"微信"},
        @{@"id": @"com.tencent.mqq", @"name": @"QQ"},
        @{@"id": @"com.alibaba.android.rimet", @"name": @"钉钉"},
        @{@"id": @"com.bytedance.ee.lark", @"name": @"飞书"},
        @{@"id": @"ph.telegra.Telegraph", @"name": @"Telegram"},
        @{@"id": @"net.whatsapp.WhatsApp", @"name": @"WhatsApp"},
        @{@"id": @"com.apple.MobileSMS", @"name": @"信息"},
    ];
}

#pragma mark 动态开关

- (id)fp_appSwitchValue:(PSSpecifier *)specifier {
    NSString *bundleID = [specifier propertyForKey:@"fpBundleID"];
    return @(fp_appEnabled(bundleID));
}

- (void)fp_setAppSwitchValue:(id)value specifier:(PSSpecifier *)specifier {
    NSString *bundleID = [specifier propertyForKey:@"fpBundleID"];
    if (bundleID.length == 0) {
        return;
    }
    NSUserDefaults *defaults = fp_defaults();
    [defaults setBool:[value boolValue] forKey:[@"app_" stringByAppendingString:bundleID]];
    [defaults synchronize];
    fp_notify(FP_NOTIFY_SETTINGS);
}

#pragma mark 按钮

- (void)fp_sendTestCapsule {
    [fp_defaults() synchronize];
    fp_notify(FP_NOTIFY_TEST);
}

- (void)fp_clearCapsules {
    fp_notify(FP_NOTIFY_CLEAR);
}

- (void)fp_showDiagnostics {
    NSUserDefaults *defaults = fp_defaults();
    NSString *hook = [defaults stringForKey:@"diagHook"];
    NSString *last = [defaults stringForKey:@"diagLast"];
    NSString *message = [NSString stringWithFormat:@"抓取入口：\n%@\n\n最近一条：\n%@\n\n收不到胶囊时：先确认总开关打开、对应 App 开关打开，再让那个 App 来一条真实消息。",
                         hook.length > 0 ? hook : @"还没抓到通知",
                         last.length > 0 ? last : @"—"];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"诊断信息"
                                                                  message:message
                                                           preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

@end
