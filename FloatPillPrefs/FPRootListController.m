// FPRootListController.m —— 设置面板
// 主页：由 Root.plist 驱动（保证任何情况下都有内容），再加「选择应用」按钮
// 分页 FPAppListController：按已安装 App 逐个生成开关行（AppSwitch.plist 模板 + setName:）
#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>

#define FP_DOMAIN @"com.gusing.floatpill"
#define FP_NOTIFY_SETTINGS "com.gusing.floatpill/settings"
#define FP_NOTIFY_TEST "com.gusing.floatpill/test"
#define FP_NOTIFY_CLEAR "com.gusing.floatpill/clear"

#pragma mark - Preferences 私有类（手写最小声明）

@interface PSListController : UIViewController
- (NSArray *)specifiers;
- (NSArray *)loadSpecifiersFromPlistName:(NSString *)name target:(id)target;
- (void)reloadSpecifier:(id)specifier;
@end

@interface PSSpecifier : NSObject
+ (instancetype)preferenceSpecifierNamed:(NSString *)name
                                 target:(id)target
                                    set:(SEL)set
                                    get:(SEL)get
                                 detail:(Class)detail
                                   cell:(NSInteger)cell
                                   edit:(Class)edit;
+ (instancetype)groupSpecifierWithName:(NSString *)name;
- (void)setProperty:(id)value forKey:(NSString *)key;
- (id)propertyForKey:(NSString *)key;
- (void)setName:(NSString *)name;
- (NSString *)name;
@end

@interface UIImage (FPAppIcon)
+ (UIImage *)_applicationIconImageForBundleIdentifier:(NSString *)bundleIdentifier
                                               format:(NSInteger)format
                                                scale:(CGFloat)scale;
@end

#pragma mark - 偏好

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

#pragma mark - 已安装应用

static BOOL fp_isGenericName(NSString *name) {
    if (name.length == 0) {
        return YES;
    }
    static NSSet *generic = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        generic = [NSSet setWithArray:@[@"应用", @"應用", @"Application", @"App", @"Untitled", @"null", @"(null)"]];
    });
    return [generic containsObject:name];
}

static NSString *fp_appDisplayName(id proxy, NSURL *bundleURL) {
    NSBundle *bundle = [NSBundle bundleWithURL:bundleURL];
    for (NSString *key in @[@"CFBundleDisplayName", @"CFBundleName"]) {
        id value = [bundle objectForInfoDictionaryKey:key];
        if ([value isKindOfClass:[NSString class]] && !fp_isGenericName(value)) {
            return value;
        }
    }
    @try {
        id localized = [proxy valueForKey:@"localizedName"];
        if ([localized isKindOfClass:[NSString class]] && !fp_isGenericName(localized)) {
            return localized;
        }
    } @catch (NSException *exception) {
    }
    NSString *fallback = [bundleURL.lastPathComponent stringByDeletingPathExtension];
    return fallback.length > 0 ? fallback : nil;
}

static NSArray *fp_fallbackApps(void) {
    return @[
        @{@"id": @"com.tencent.xin", @"name": @"微信"},
        @{@"id": @"com.tencent.mqq", @"name": @"QQ"},
        @{@"id": @"com.alibaba.android.rimet", @"name": @"钉钉"},
        @{@"id": @"com.bytedance.ee.lark", @"name": @"飞书"},
        @{@"id": @"com.ss.iphone.ugc.Aweme", @"name": @"抖音"},
        @{@"id": @"ph.telegra.Telegraph", @"name": @"Telegram"},
        @{@"id": @"net.whatsapp.WhatsApp", @"name": @"WhatsApp"},
    ];
}

static NSArray *fp_appList(void) {
    static NSArray *cached = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSMutableArray *result = [NSMutableArray array];
        NSMutableSet *seen = [NSMutableSet set];
        @try {
            Class workspaceClass = NSClassFromString(@"LSApplicationWorkspace");
            id workspace = [workspaceClass performSelector:@selector(defaultWorkspace)];
            NSArray *all = [workspace performSelector:@selector(allApplications)];
            for (id proxy in all) {
                @try {
                    NSString *bundleID = [proxy valueForKey:@"bundleIdentifier"];
                    NSURL *bundleURL = [proxy valueForKey:@"bundleURL"];
                    if (![bundleID isKindOfClass:[NSString class]] || bundleID.length == 0) {
                        continue;
                    }
                    if (![bundleURL isKindOfClass:[NSURL class]]) {
                        continue;
                    }
                    if (![bundleURL.path containsString:@"/Bundle/Application/"]) {
                        continue;
                    }
                    if ([seen containsObject:bundleID]) {
                        continue;
                    }
                    NSString *name = fp_appDisplayName(proxy, bundleURL);
                    if (name.length == 0) {
                        continue;
                    }
                    [seen addObject:bundleID];
                    [result addObject:@{@"id": bundleID, @"name": name}];
                } @catch (NSException *exception) {
                    continue;
                }
            }
        } @catch (NSException *exception) {
        }

        if (result.count == 0) {
            cached = fp_fallbackApps();
            return;
        }
        [result sortUsingComparator:^NSComparisonResult(NSDictionary *left, NSDictionary *right) {
            return [left[@"name"] localizedStandardCompare:right[@"name"]];
        }];
        cached = [result copy];
    });
    return cached;
}

static NSUInteger fp_enabledAppCount(void) {
    NSUInteger count = 0;
    for (NSDictionary *app in fp_appList()) {
        if (fp_appEnabled(app[@"id"])) {
            count++;
        }
    }
    return count;
}

static NSString *fp_appLinkTitle(NSUInteger count) {
    return [NSString stringWithFormat:@"选择应用…（已开启 %lu 个）", (unsigned long)count];
}

static UIImage *fp_appIcon(NSString *bundleID) {
    static BOOL checked = NO;
    static BOOL hasUIKitIcon = NO;
    if (!checked) {
        checked = YES;
        hasUIKitIcon = [UIImage respondsToSelector:@selector(_applicationIconImageForBundleIdentifier:format:scale:)];
    }
    if (hasUIKitIcon) {
        @try {
            UIImage *icon = [UIImage _applicationIconImageForBundleIdentifier:bundleID
                                                                      format:0
                                                                       scale:[UIScreen mainScreen].scale];
            if (icon) {
                return icon;
            }
        } @catch (NSException *exception) {
        }
    }
    @try {
        Class proxyClass = NSClassFromString(@"LSApplicationProxy");
        id proxy = [proxyClass performSelector:@selector(applicationProxyForIdentifier:) withObject:bundleID];
        id data = [proxy valueForKey:@"iconData"];
        if ([data isKindOfClass:[NSData class]] && [(NSData *)data length] > 0) {
            return [UIImage imageWithData:data];
        }
    } @catch (NSException *exception) {
    }
    return nil;
}

static void fp_applyIcon(PSSpecifier *specifier, NSString *bundleID) {
    @try {
        SEL setup = NSSelectorFromString(@"setupIconImageWithBundle:");
        if ([specifier respondsToSelector:setup]) {
            [(id)specifier performSelector:setup withObject:bundleID];
        }
    } @catch (NSException *exception) {
    }
    if ([specifier propertyForKey:@"iconImage"] != nil) {
        return;
    }
    UIImage *icon = fp_appIcon(bundleID);
    if (icon) {
        [specifier setProperty:icon forKey:@"iconImage"];
    }
}

// 兜底提示行：面板出问题时至少能看见原因，而不是白屏
static PSSpecifier *FPNoticeSpecifier(NSString *text) {
    PSSpecifier *specifier = nil;
    @try {
        if ([PSSpecifier respondsToSelector:@selector(groupSpecifierWithName:)]) {
            specifier = [PSSpecifier groupSpecifierWithName:@""];
        }
    } @catch (NSException *exception) {
        specifier = nil;
    }
    if (specifier == nil) {
        @try {
            specifier = [PSSpecifier preferenceSpecifierNamed:@""
                                                       target:nil
                                                          set:NULL
                                                          get:NULL
                                                       detail:NULL
                                                         cell:0
                                                         edit:NULL];
        } @catch (NSException *exception) {
            specifier = nil;
        }
    }
    if (specifier) {
        [specifier setProperty:text forKey:@"footerText"];
    }
    return specifier;
}

#pragma mark - 应用选择页

@interface FPAppListController : PSListController
@end

@implementation FPAppListController {
    NSMutableArray *_fpSpecifiers;
    BOOL _fpBuilt;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"选择应用";
}

- (NSArray *)specifiers {
    if (_fpBuilt) {
        return _fpSpecifiers;
    }
    _fpBuilt = YES;
    _fpSpecifiers = [NSMutableArray array];

    @try {
        NSArray *apps = fp_appList();
        if (apps.count == 0) {
            PSSpecifier *notice = FPNoticeSpecifier(@"没枚举到已安装的 App。");
            if (notice) {
                [_fpSpecifiers addObject:notice];
            }
            return _fpSpecifiers;
        }

        // 已开启的排前面，其余按名称拼音序
        NSArray *sorted = [apps sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *left, NSDictionary *right) {
            BOOL leftOn = fp_appEnabled(left[@"id"]);
            BOOL rightOn = fp_appEnabled(right[@"id"]);
            if (leftOn != rightOn) {
                return leftOn ? NSOrderedAscending : NSOrderedDescending;
            }
            return [left[@"name"] localizedStandardCompare:right[@"name"]];
        }];

        for (NSDictionary *app in sorted) {
            @try {
                NSArray *template = [self loadSpecifiersFromPlistName:@"AppSwitch" target:self];
                PSSpecifier *specifier = template.count > 0 ? template.firstObject : nil;
                if (specifier == nil) {
                    break;
                }
                NSString *bundleID = app[@"id"];
                // 关键：显示名必须写 name，写 label 属性是无效的
                [specifier setName:app[@"name"]];
                [specifier setProperty:bundleID forKey:@"fpBundleID"];
                [specifier setProperty:(fp_appEnabled(bundleID) ? @YES : @NO) forKey:@"default"];
                fp_applyIcon(specifier, bundleID);
                [_fpSpecifiers addObject:specifier];
            } @catch (NSException *exception) {
                continue;
            }
        }

        if (_fpSpecifiers.count == 0) {
            PSSpecifier *notice = FPNoticeSpecifier(@"应用列表模板加载失败（AppSwitch.plist 缺失），重装一次 deb 试试。");
            if (notice) {
                [_fpSpecifiers addObject:notice];
            }
        }
    } @catch (NSException *exception) {
        [_fpSpecifiers removeAllObjects];
        PSSpecifier *notice = FPNoticeSpecifier([NSString stringWithFormat:@"应用列表加载失败：%@", exception.reason ?: exception.name]);
        if (notice) {
            [_fpSpecifiers addObject:notice];
        }
    }
    return _fpSpecifiers;
}

- (id)fp_appSwitchValue:(PSSpecifier *)specifier {
    return @(fp_appEnabled([specifier propertyForKey:@"fpBundleID"]));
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

@end

#pragma mark - 主页

@interface FPRootListController : PSListController
@end

@implementation FPRootListController {
    NSMutableArray *_fpSpecifiers;
    BOOL _fpBuilt;
    PSSpecifier *_fpAppLink;
    NSUInteger _fpAppLinkCount;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"悬浮胶囊";
}

- (NSArray *)specifiers {
    if (_fpBuilt) {
        return _fpSpecifiers;
    }
    _fpBuilt = YES;
    _fpSpecifiers = [NSMutableArray array];

    @try {
        NSArray *root = [self loadSpecifiersFromPlistName:@"Root" target:self];
        if (root.count > 0) {
            [_fpSpecifiers addObjectsFromArray:root];
        }
        [self fp_prepareAppPicker];
    } @catch (NSException *exception) {
        [_fpSpecifiers removeAllObjects];
        PSSpecifier *notice = FPNoticeSpecifier([NSString stringWithFormat:@"面板加载失败：%@", exception.reason ?: exception.name]);
        if (notice) {
            [_fpSpecifiers addObject:notice];
        }
    }

    if (_fpSpecifiers.count == 0) {
        PSSpecifier *notice = FPNoticeSpecifier(@"面板资源没装进来（Root.plist 缺失），重装一次 deb 试试。");
        if (notice) {
            [_fpSpecifiers addObject:notice];
        }
    }
    return _fpSpecifiers;
}

// 找到「选择应用」按钮，把已开启数量写进它的文案
- (void)fp_prepareAppPicker {
    for (PSSpecifier *specifier in _fpSpecifiers) {
        @try {
            id action = [specifier propertyForKey:@"action"];
            if ([action isKindOfClass:[NSString class]] && [action isEqualToString:@"fp_openAppPicker"]) {
                _fpAppLink = specifier;
                break;
            }
        } @catch (NSException *exception) {
            continue;
        }
    }
    _fpAppLinkCount = fp_enabledAppCount();
    if (_fpAppLink) {
        [_fpAppLink setName:fp_appLinkTitle(_fpAppLinkCount)];
    }
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    if (_fpAppLink == nil) {
        return;
    }
    NSUInteger count = fp_enabledAppCount();
    if (count == _fpAppLinkCount) {
        return;
    }
    _fpAppLinkCount = count;
    [_fpAppLink setName:fp_appLinkTitle(count)];
    @try {
        [self reloadSpecifier:_fpAppLink];
    } @catch (NSException *exception) {
    }
}

#pragma mark 按钮

- (void)fp_openAppPicker {
    FPAppListController *controller = [[FPAppListController alloc] init];
    if (controller == nil) {
        return;
    }
    UINavigationController *navigationController = self.navigationController;
    if (navigationController) {
        [navigationController pushViewController:controller animated:YES];
    }
}

- (void)fp_sendTestCapsule {
    [fp_defaults() synchronize];
    fp_notify(FP_NOTIFY_TEST);
}

- (void)fp_clearCapsules {
    fp_notify(FP_NOTIFY_CLEAR);
}

- (void)fp_showDiagnostics {
    NSUserDefaults *defaults = fp_defaults();
    [defaults synchronize];

    NSString *boot = [defaults stringForKey:@"diagBoot"];
    NSString *window = [defaults stringForKey:@"diagWindow"];
    NSString *hook = [defaults stringForKey:@"diagHook"];
    NSString *last = [defaults stringForKey:@"diagLast"];
    NSString *pills = [defaults stringForKey:@"diagPills"];

    NSMutableArray *enabled = [NSMutableArray array];
    for (NSDictionary *app in fp_appList()) {
        if (fp_appEnabled(app[@"id"])) {
            [enabled addObject:app[@"name"]];
        }
    }

    NSString *message = [NSString stringWithFormat:
                         @"插件加载：%@\n窗口：%@\n钩子入口：%@\n最近一条：%@\n当前胶囊：%@\n\n已开启（%lu）：%@\n\n收不到胶囊时按顺序看：① 插件加载不是「—」= dylib 进了 SpringBoard；② 钩子入口有值 = 抓到了通知；③ 已开启里有目标 App。",
                         boot.length > 0 ? boot : @"—（没加载，先注销一次）",
                         window.length > 0 ? window : @"—",
                         hook.length > 0 ? hook : @"—",
                         last.length > 0 ? last : @"—",
                         pills.length > 0 ? pills : @"—",
                         (unsigned long)enabled.count,
                         enabled.count > 0 ? [enabled componentsJoinedByString:@"、"] : @"无"];

    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"诊断信息"
                                                                  message:message
                                                           preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

@end
