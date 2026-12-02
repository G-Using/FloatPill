// FPRootListController.m —— 设置面板
// 主页：总开关 / 应用入口 / 外观 / 操作
// 分页 FPAppListController：枚举「已安装的 App」逐个开关（带图标）
#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>

#define FP_DOMAIN @"com.gusing.floatpill"
#define FP_NOTIFY_SETTINGS "com.gusing.floatpill/settings"
#define FP_NOTIFY_TEST "com.gusing.floatpill/test"
#define FP_NOTIFY_CLEAR "com.gusing.floatpill/clear"

#pragma mark - Preferences 私有类（不引头文件，手写最小声明）

// PSCellType，取值顺序与 Preferences.framework 一致
static const NSInteger FPCellGroup  = 0;
static const NSInteger FPCellLink   = 1;
static const NSInteger FPCellSlider = 5;
static const NSInteger FPCellSwitch = 6;
static const NSInteger FPCellButton = 13;

@interface PSListController : UIViewController
- (NSArray *)specifiers;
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
- (void)setProperty:(id)value forKey:(NSString *)key;
- (id)propertyForKey:(NSString *)key;
- (void)setName:(NSString *)name;
- (NSString *)name;
@end

// UIKit 私有接口：直接取 App 图标（Home Screen 那套图标）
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

// 只枚举用户自己装的 App（系统 App 没有胶囊需求），结果缓存一次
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

// 优先让 Preferences 自己按 bundle id 装图标，失败就用自己取的图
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

#pragma mark - specifier 构造

static PSSpecifier *FPGroupSpecifier(NSString *label, NSString *footer) {
    PSSpecifier *specifier = [PSSpecifier preferenceSpecifierNamed:label
                                                            target:nil
                                                               set:NULL
                                                               get:NULL
                                                            detail:NULL
                                                              cell:FPCellGroup
                                                              edit:NULL];
    if (label.length > 0) {
        [specifier setProperty:label forKey:@"label"];
    }
    if (footer.length > 0) {
        [specifier setProperty:footer forKey:@"footerText"];
    }
    return specifier;
}

static NSString *fp_appLinkTitle(NSUInteger count) {
    return [NSString stringWithFormat:@"选择应用（已开启 %lu 个）", (unsigned long)count];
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

    NSArray *apps = fp_appList();
    // 已开启的排前面，其余按名称拼音序
    NSArray *sorted = [apps sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *left, NSDictionary *right) {
        BOOL leftOn = fp_appEnabled(left[@"id"]);
        BOOL rightOn = fp_appEnabled(right[@"id"]);
        if (leftOn != rightOn) {
            return leftOn ? NSOrderedAscending : NSOrderedDescending;
        }
        return [left[@"name"] localizedStandardCompare:right[@"name"]];
    }];

    NSString *header = [NSString stringWithFormat:@"已安装 %lu 个 App", (unsigned long)sorted.count];
    [_fpSpecifiers addObject:FPGroupSpecifier(header,
                                              @"打开开关的 App 来消息时才弹胶囊，关掉就只走系统横幅；改完立即生效。已开启的排在前面。")];

    for (NSDictionary *app in sorted) {
        NSString *bundleID = app[@"id"];
        PSSpecifier *specifier = [PSSpecifier preferenceSpecifierNamed:app[@"name"]
                                                                target:self
                                                                   set:@selector(fp_setAppSwitchValue:specifier:)
                                                                   get:@selector(fp_appSwitchValue:)
                                                                detail:NULL
                                                                  cell:FPCellSwitch
                                                                  edit:NULL];
        [specifier setProperty:bundleID forKey:@"fpBundleID"];
        [specifier setProperty:FP_DOMAIN forKey:@"defaults"];
        [specifier setProperty:[@"app_" stringByAppendingString:bundleID] forKey:@"key"];
        [specifier setProperty:@(fp_appEnabled(bundleID)) forKey:@"default"];
        [specifier setProperty:@FP_NOTIFY_SETTINGS forKey:@"PostNotification"];
        fp_applyIcon(specifier, bundleID);
        [_fpSpecifiers addObject:specifier];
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

- (PSSpecifier *)fp_switchNamed:(NSString *)name key:(NSString *)key def:(BOOL)def {
    PSSpecifier *specifier = [PSSpecifier preferenceSpecifierNamed:name
                                                            target:self
                                                               set:@selector(fp_setSwitchValue:specifier:)
                                                               get:@selector(fp_switchValue:)
                                                            detail:NULL
                                                              cell:FPCellSwitch
                                                              edit:NULL];
    [specifier setProperty:key forKey:@"fpKey"];
    [specifier setProperty:@(def) forKey:@"fpDefault"];
    // 双保险：万一自定义 get/set 没被采纳，单元格还能走 Preferences 自带的 defaults 读写
    [specifier setProperty:FP_DOMAIN forKey:@"defaults"];
    [specifier setProperty:key forKey:@"key"];
    [specifier setProperty:@(def) forKey:@"default"];
    [specifier setProperty:@FP_NOTIFY_SETTINGS forKey:@"PostNotification"];
    return specifier;
}

- (PSSpecifier *)fp_buttonNamed:(NSString *)name action:(SEL)action {
    PSSpecifier *specifier = [PSSpecifier preferenceSpecifierNamed:name
                                                            target:self
                                                               set:NULL
                                                               get:NULL
                                                            detail:NULL
                                                              cell:FPCellButton
                                                              edit:NULL];
    [specifier setProperty:NSStringFromSelector(action) forKey:@"action"];
    return specifier;
}

- (NSArray *)specifiers {
    if (_fpBuilt) {
        return _fpSpecifiers;
    }
    _fpBuilt = YES;
    _fpSpecifiers = [NSMutableArray array];

    [_fpSpecifiers addObject:FPGroupSpecifier(@"通用", nil)];
    [_fpSpecifiers addObject:[self fp_switchNamed:@"启用" key:@"enabled" def:YES]];
    [_fpSpecifiers addObject:[self fp_switchNamed:@"保留系统横幅" key:@"keepBanner" def:YES]];
    [_fpSpecifiers addObject:[self fp_switchNamed:@"显示未读数字" key:@"showCount" def:YES]];
    [_fpSpecifiers addObject:[self fp_switchNamed:@"点击直达会话" key:@"jumpToChat" def:YES]];

    _fpAppLinkCount = fp_enabledAppCount();
    _fpAppLink = [PSSpecifier preferenceSpecifierNamed:fp_appLinkTitle(_fpAppLinkCount)
                                                target:self
                                                   set:NULL
                                                   get:NULL
                                                detail:[FPAppListController class]
                                                  cell:FPCellLink
                                                  edit:NULL];
    [_fpSpecifiers addObject:FPGroupSpecifier(@"应用", @"点进去从已安装的 App 里挑，只有打开开关的才会弹胶囊。")];
    [_fpSpecifiers addObject:_fpAppLink];

    [_fpSpecifiers addObject:FPGroupSpecifier(@"外观", nil)];
    [_fpSpecifiers addObject:[self fp_switchNamed:@"贴在屏幕左侧" key:@"edgeLeft" def:NO]];

    PSSpecifier *slider = [PSSpecifier preferenceSpecifierNamed:@"自动消失（秒，0 为不消失）"
                                                         target:self
                                                            set:NULL
                                                            get:NULL
                                                         detail:NULL
                                                           cell:FPCellSlider
                                                           edit:NULL];
    [slider setProperty:FP_DOMAIN forKey:@"defaults"];
    [slider setProperty:@"autoHide" forKey:@"key"];
    [slider setProperty:@0 forKey:@"min"];
    [slider setProperty:@30 forKey:@"max"];
    [slider setProperty:@8 forKey:@"default"];
    [slider setProperty:@YES forKey:@"showValue"];
    [slider setProperty:@"com.gusing.floatpill/settings" forKey:@"PostNotification"];
    [_fpSpecifiers addObject:slider];

    [_fpSpecifiers addObject:FPGroupSpecifier(@"其他", nil)];
    [_fpSpecifiers addObject:[self fp_buttonNamed:@"发送测试胶囊" action:@selector(fp_sendTestCapsule)]];
    [_fpSpecifiers addObject:[self fp_buttonNamed:@"清除全部胶囊" action:@selector(fp_clearCapsules)]];
    [_fpSpecifiers addObject:[self fp_buttonNamed:@"查看诊断信息" action:@selector(fp_showDiagnostics)]];

    [_fpSpecifiers addObject:FPGroupSpecifier(@"",
                                              @"设置改完立即生效，不需要注销。长按胶囊可手动关闭，拖动后会自动吸附到最近的屏幕边缘。")];
    return _fpSpecifiers;
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    if (_fpAppLink == nil) {
        return;
    }
    // 从选择页返回时刷新「已开启 N 个」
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

#pragma mark 开关读写

- (id)fp_switchValue:(PSSpecifier *)specifier {
    NSString *key = [specifier propertyForKey:@"fpKey"];
    if (key.length == 0) {
        return @NO;
    }
    NSUserDefaults *defaults = fp_defaults();
    if ([defaults objectForKey:key] == nil) {
        return [specifier propertyForKey:@"fpDefault"] ?: @NO;
    }
    return @([defaults boolForKey:key]);
}

- (void)fp_setSwitchValue:(id)value specifier:(PSSpecifier *)specifier {
    NSString *key = [specifier propertyForKey:@"fpKey"];
    if (key.length == 0) {
        return;
    }
    NSUserDefaults *defaults = fp_defaults();
    [defaults setBool:[value boolValue] forKey:key];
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
    [defaults synchronize];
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
