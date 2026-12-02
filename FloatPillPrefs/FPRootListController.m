// FPRootListController.m —— FloatPill 设置面板（0.4.0）
//
// 铁律：面板里任何方法都不许在主线程做重活。
//
// 0.3.0 白屏 / 点了没反应 / 退回桌面的根因就在这里：-specifiers 第一次被调用时
// 同步做了三件极慢的事 ——
//   ① allApplications 枚举 200+ 个 App，逐个读 Info.plist（磁盘 I/O）
//   ② 循环里调 200 次 loadSpecifiersFromPlistName:（200 次 plist 解析）
//   ③ 同步解码 200 个 App 图标
// 设置 App 主线程被锁死，watchdog 直接把进程杀掉，于是「点了没反应 → 闪退 → 再进还是空白」。
//
// 0.4.0 的做法：
//   · 根页完全交给 Root.plist，不重写 -specifiers，不枚举任何 App
//   · 应用分页第一帧只返回一行「正在读取…」，枚举丢到后台，完成后回主线程重建
//   · 图标只在 cell 真正可见时才取，带 NSCache
//   · 诊断信息只读 NSUserDefaults，不碰 LaunchServices

#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <objc/runtime.h>

#define FP_DOMAIN @"com.gusing.floatpill"
#define FP_NOTIFY_SETTINGS "com.gusing.floatpill/settings"
#define FP_NOTIFY_TEST "com.gusing.floatpill/test"
#define FP_NOTIFY_CLEAR "com.gusing.floatpill/clear"

#pragma mark - Preferences 私有接口（最小声明）

@interface PSListController : UIViewController
- (UITableView *)table;
- (NSArray *)specifiers;
- (void)setSpecifiers:(NSArray *)specifiers;
- (void)reloadSpecifiers;
- (void)reloadSpecifier:(id)specifier;
- (NSArray *)loadSpecifiersFromPlistName:(NSString *)name target:(id)target;
@end

@interface PSSpecifier : NSObject
+ (instancetype)preferenceSpecifierNamed:(NSString *)name
                                 target:(id)target
                                    set:(SEL)set
                                    get:(SEL)get
                                 detail:(Class)detail
                                   cell:(int)cell
                                   edit:(Class)edit;
+ (instancetype)groupSpecifierWithName:(NSString *)name;
- (void)setProperty:(id)value forKey:(NSString *)key;
- (id)propertyForKey:(NSString *)key;
- (void)setName:(NSString *)name;
- (NSString *)name;
@end

@interface UIImage (FPAppIcon)
+ (UIImage *)_applicationIconImageForBundleIdentifier:(NSString *)bundleID
                                               format:(int)format
                                                scale:(CGFloat)scale;
@end

// PSCellType（iOS 3 ~ 16 顺序稳定）
enum {
    kFPGroupCell      = 0,
    kFPTitleValueCell = 4,
    kFPSwitchCell     = 6,
    kFPButtonCell     = 13,
};

static char kFPIconAppliedKey;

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
    NSUserDefaults *defaults = fp_defaults();
    NSString *key = [@"app_" stringByAppendingString:bundleID];
    if ([defaults objectForKey:key] != nil) {
        return [defaults boolForKey:key];
    }
    return [bundleID isEqualToString:@"com.tencent.xin"] || [bundleID isEqualToString:@"com.tencent.mqq"];
}

// 只读 NSUserDefaults 里 app_ 开头的键，不碰 LaunchServices —— 毫秒级
static NSArray *fp_enabledBundleIDs(void) {
    NSDictionary *all = [fp_defaults() dictionaryRepresentation];
    NSMutableArray *result = [NSMutableArray array];
    for (NSString *key in all) {
        if (![key hasPrefix:@"app_"]) {
            continue;
        }
        id value = [all objectForKey:key];
        if ([value isKindOfClass:[NSNumber class]] && [value boolValue]) {
            [result addObject:[key substringFromIndex:4]];
        }
    }
    return result;
}

#pragma mark - specifier 小工具

static PSSpecifier *fp_group(NSString *name) {
    PSSpecifier *specifier = nil;
    @try {
        if ([PSSpecifier respondsToSelector:@selector(groupSpecifierWithName:)]) {
            specifier = [PSSpecifier groupSpecifierWithName:name ?: @""];
        }
    } @catch (NSException *exception) {
        specifier = nil;
    }
    if (specifier == nil) {
        @try {
            specifier = [PSSpecifier preferenceSpecifierNamed:name ?: @""
                                                       target:nil
                                                          set:NULL
                                                          get:NULL
                                                       detail:nil
                                                         cell:kFPGroupCell
                                                         edit:nil];
        } @catch (NSException *exception) {
            specifier = nil;
        }
    }
    return specifier;
}

static PSSpecifier *fp_titleRow(NSString *title, NSString *value) {
    PSSpecifier *specifier = nil;
    @try {
        specifier = [PSSpecifier preferenceSpecifierNamed:title ?: @""
                                                   target:nil
                                                      set:NULL
                                                      get:NULL
                                                   detail:nil
                                                     cell:kFPTitleValueCell
                                                     edit:nil];
        if (value.length > 0) {
            [specifier setProperty:value forKey:@"value"];
        }
    } @catch (NSException *exception) {
        specifier = nil;
    }
    return specifier;
}

#pragma mark - 图标（按需 + 缓存）

static UIImage *fp_cellIcon(NSString *bundleID) {
    static NSCache *cache = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        cache = [[NSCache alloc] init];
        cache.countLimit = 120;
    });
    UIImage *cached = [cache objectForKey:bundleID];
    if (cached) {
        return cached;
    }
    UIImage *icon = nil;
    @try {
        if ([[UIImage class] respondsToSelector:@selector(_applicationIconImageForBundleIdentifier:format:scale:)]) {
            // scale 用 2.0：60pt 的图标槽，3x 原图纯属浪费内存
            icon = [UIImage _applicationIconImageForBundleIdentifier:bundleID format:0 scale:2.0];
        }
    } @catch (NSException *exception) {
        icon = nil;
    }
    if (!icon) {
        @try {
            Class proxyClass = NSClassFromString(@"LSApplicationProxy");
            id proxy = [proxyClass performSelector:@selector(applicationProxyForIdentifier:) withObject:bundleID];
            id data = [proxy valueForKey:@"iconData"];
            if ([data isKindOfClass:[NSData class]] && [(NSData *)data length] > 0) {
                icon = [UIImage imageWithData:data];
            }
        } @catch (NSException *exception) {
            icon = nil;
        }
    }
    if (icon) {
        [cache setObject:icon forKey:bundleID];
    }
    return icon;
}

#pragma mark - 应用枚举

// 主线程做这一步：allApplications 走 LaunchServices 内存缓存，很快；
// localizedName 也是内存属性，绝大多数 App 一次就拿到名字。
static NSArray *fp_collectApps(NSArray *proxies) {
    NSMutableArray *raw = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    for (id proxy in proxies) {
        @autoreleasepool {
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
                    continue;   // 只要用户装的 App，滤掉系统 App / 插件
                }
                if ([seen containsObject:bundleID]) {
                    continue;
                }
                [seen addObject:bundleID];

                NSString *name = @"";
                id localized = [proxy valueForKey:@"localizedName"];
                if ([localized isKindOfClass:[NSString class]] && [localized length] > 0) {
                    name = localized;
                }
                [raw addObject:@{@"id": bundleID, @"url": bundleURL, @"name": name}];
            } @catch (NSException *exception) {
                continue;
            }
        }
    }
    return raw;
}

// 后台做这一步：只有缺名字的才去读 Info.plist（磁盘 I/O），顺便排序
static NSArray *fp_resolveApps(NSArray *raw) {
    NSMutableArray *result = [NSMutableArray array];
    for (NSDictionary *item in raw) {
        @autoreleasepool {
            NSString *name = item[@"name"];
            NSURL *bundleURL = item[@"url"];
            if (name.length == 0 && [bundleURL isKindOfClass:[NSURL class]]) {
                NSURL *infoURL = [bundleURL URLByAppendingPathComponent:@"Info.plist"];
                NSDictionary *info = [NSDictionary dictionaryWithContentsOfURL:infoURL];
                for (NSString *key in @[@"CFBundleDisplayName", @"CFBundleName"]) {
                    id value = [info objectForKey:key];
                    if ([value isKindOfClass:[NSString class]] && [value length] > 0) {
                        name = value;
                        break;
                    }
                }
            }
            if (name.length == 0) {
                name = [[bundleURL.lastPathComponent stringByDeletingPathExtension] copy];
            }
            if (name.length == 0) {
                continue;
            }
            [result addObject:@{@"id": item[@"id"], @"name": name}];
        }
    }
    [result sortUsingComparator:^NSComparisonResult(NSDictionary *left, NSDictionary *right) {
        return [left[@"name"] localizedStandardCompare:right[@"name"]];
    }];
    return result;
}

#pragma mark - 应用选择页

@interface FPAppListController : PSListController
@end

@implementation FPAppListController {
    NSArray *_rows;
    NSArray *_apps;
    BOOL _loading;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"选择应用";
    if (_rows == nil) {
        _rows = @[fp_group(@"正在读取已安装应用…")];
        [self fp_safeReload];
        [self fp_loadApps];
    }
}

// 首次可能在 init 阶段被父类调用：必须立刻返回，绝不做任何查询
- (NSArray *)specifiers {
    return _rows ?: @[];
}

- (void)fp_safeReload {
    // 双保险：父类内部可能自己缓存了一份 specifier 数组（它默认会去加载 bundle 里的
    // Root.plist，也就是主页内容），所以除了重写 -specifiers，还要把数据塞回父类。
    @try {
        if ([self respondsToSelector:@selector(setSpecifiers:)]) {
            [(id)self performSelector:@selector(setSpecifiers:) withObject:_rows ?: @[]];
        }
    } @catch (NSException *exception) {
    }
    @try {
        [self reloadSpecifiers];
    } @catch (NSException *exception) {
    }
}

- (void)fp_loadApps {
    if (_loading) {
        return;
    }
    _loading = YES;

    NSArray *proxies = @[];
    @try {
        Class workspaceClass = NSClassFromString(@"LSApplicationWorkspace");
        id workspace = [workspaceClass performSelector:@selector(defaultWorkspace)];
        id all = [workspace performSelector:@selector(allApplications)];
        if ([all isKindOfClass:[NSArray class]]) {
            proxies = all;
        }
    } @catch (NSException *exception) {
        proxies = @[];
    }

    NSArray *raw = fp_collectApps(proxies);

    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSArray *apps = fp_resolveApps(raw);
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (!strongSelf) {
                return;
            }
            strongSelf->_loading = NO;
            strongSelf->_apps = apps;
            [strongSelf fp_buildRows];
        });
    });
}

- (void)fp_buildRows {
    NSMutableArray *rows = [NSMutableArray array];

    if (_apps.count == 0) {
        PSSpecifier *notice = fp_group(@"没枚举到已安装的 App。可退出设置重进一次；仍为空就把这句话告诉我。");
        if (notice) {
            [rows addObject:notice];
        }
        _rows = rows;
        [self fp_safeReload];
        return;
    }

    // 已开启的排前面，其余按名字排序
    NSArray *sorted = [_apps sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *left, NSDictionary *right) {
        BOOL leftOn = fp_appEnabled(left[@"id"]);
        BOOL rightOn = fp_appEnabled(right[@"id"]);
        if (leftOn != rightOn) {
            return leftOn ? NSOrderedAscending : NSOrderedDescending;
        }
        return [left[@"name"] localizedStandardCompare:right[@"name"]];
    }];

    for (NSDictionary *app in sorted) {
        @try {
            PSSpecifier *specifier = [PSSpecifier preferenceSpecifierNamed:app[@"name"]
                                                                   target:self
                                                                      set:@selector(fp_setSwitch:specifier:)
                                                                      get:@selector(fp_getSwitch:)
                                                                   detail:nil
                                                                     cell:kFPSwitchCell
                                                                     edit:nil];
            if (specifier == nil) {
                continue;
            }
            [specifier setProperty:app[@"id"] forKey:@"fpBundleID"];
            [rows addObject:specifier];
        } @catch (NSException *exception) {
            continue;
        }
    }

    _rows = rows;
    [self fp_safeReload];
}

- (id)fp_getSwitch:(PSSpecifier *)specifier {
    return @(fp_appEnabled([specifier propertyForKey:@"fpBundleID"]));
}

- (void)fp_setSwitch:(id)value specifier:(PSSpecifier *)specifier {
    NSString *bundleID = [specifier propertyForKey:@"fpBundleID"];
    if (bundleID.length == 0) {
        return;
    }
    NSUserDefaults *defaults = fp_defaults();
    [defaults setBool:[value boolValue] forKey:[@"app_" stringByAppendingString:bundleID]];
    [defaults synchronize];
    fp_notify(FP_NOTIFY_SETTINGS);
}

#pragma mark 图标：只给真正上屏的行取图

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [self fp_applyVisibleIcons];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
}

- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
    [self fp_applyVisibleIcons];
}

- (void)fp_applyVisibleIcons {
    if (_rows.count == 0) {
        return;
    }
    UITableView *table = [self table];
    if (table == nil) {
        return;
    }
    NSArray *indexPaths = [table indexPathsForVisibleRows];
    for (NSIndexPath *indexPath in indexPaths) {
        if (indexPath.row < 0 || indexPath.row >= (NSInteger)_rows.count) {
            continue;
        }
        PSSpecifier *specifier = _rows[indexPath.row];
        if (![specifier isKindOfClass:[PSSpecifier class]]) {
            continue;
        }
        NSString *bundleID = [specifier propertyForKey:@"fpBundleID"];
        if (bundleID.length == 0) {
            continue;
        }
        UITableViewCell *cell = [table cellForRowAtIndexPath:indexPath];
        if (cell == nil) {
            continue;
        }
        if (objc_getAssociatedObject(cell, &kFPIconAppliedKey) != nil) {
            continue;
        }
        UIImage *icon = fp_cellIcon(bundleID);
        if (icon == nil) {
            continue;
        }
        @try {
            if ([cell respondsToSelector:@selector(setIcon:)]) {
                [(id)cell setIcon:icon];
            } else {
                cell.imageView.image = icon;
            }
            objc_setAssociatedObject(cell, &kFPIconAppliedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        } @catch (NSException *exception) {
        }
    }
}

@end

#pragma mark - 主页

@interface FPRootListController : PSListController
@end

@implementation FPRootListController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"悬浮胶囊";
}

// 内容全部由 Root.plist 渲染（父类自动加载），这里只做一件事：
// 万一 plist 没装进来，给一行说明，绝不留白屏。
- (NSArray *)specifiers {
    NSArray *base = nil;
    @try {
        base = [super specifiers];
    } @catch (NSException *exception) {
        base = nil;
    }
    if (base.count > 0) {
        return base;
    }
    PSSpecifier *notice = fp_group(@"面板资源缺失（Root.plist 没装进来）。用 Sileo 重新安装一次 deb 即可。");
    return notice ? @[notice] : @[];
}

- (void)fp_openAppPicker {
    FPAppListController *controller = [[FPAppListController alloc] init];
    if (controller == nil) {
        return;
    }
    UINavigationController *navigationController = self.navigationController;
    if (navigationController) {
        [navigationController pushViewController:controller animated:YES];
        return;
    }
    UINavigationController *wrapper = [[UINavigationController alloc] initWithRootViewController:controller];
    [self presentViewController:wrapper animated:YES completion:nil];
}

- (void)fp_sendTestCapsule {
    [fp_defaults() synchronize];
    fp_notify(FP_NOTIFY_TEST);

    // 面板里立刻给反馈：按钮到底响应了没、SpringBoard 侧到底加载了没
    NSString *boot = [fp_defaults() stringForKey:@"diagBoot"];
    NSString *message;
    if (boot.length > 0) {
        message = [NSString stringWithFormat:@"已发送。\n\n插件状态：%@\n\n5 秒内屏幕边缘没出现胶囊，就把这段状态发给我。", boot];
    } else {
        message = @"已发送，但插件没有加载（诊断为空）。\n\n请用 Sileo 重新安装一次，安装完等桌面自己重启（postinst 会自动注销）。";
    }
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"测试胶囊"
                                                                   message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)fp_clearCapsules {
    fp_notify(FP_NOTIFY_CLEAR);
}

// 诊断只读 NSUserDefaults，绝不枚举 App —— 保证 100% 打得开
- (void)fp_showDiagnostics {
    NSUserDefaults *defaults = fp_defaults();
    [defaults synchronize];

    NSString *boot = [defaults stringForKey:@"diagBoot"];
    NSString *window = [defaults stringForKey:@"diagWindow"];
    NSString *hook = [defaults stringForKey:@"diagHook"];
    NSString *last = [defaults stringForKey:@"diagLast"];
    NSString *pills = [defaults stringForKey:@"diagPills"];

    NSArray *enabled = fp_enabledBundleIDs();
    NSString *enabledText;
    if (enabled.count == 0) {
        enabledText = @"无";
    } else if (enabled.count <= 6) {
        enabledText = [enabled componentsJoinedByString:@"、"];
    } else {
        NSArray *head = [enabled subarrayWithRange:NSMakeRange(0, 6)];
        enabledText = [NSString stringWithFormat:@"%@ 等 %lu 个",
                       [head componentsJoinedByString:@"、"], (unsigned long)enabled.count];
    }

    NSString *message = [NSString stringWithFormat:
                         @"插件：%@\n窗口：%@\n钩子入口：%@\n最近一条：%@\n当前胶囊：%@\n\n已开启 App（%lu）：%@",
                         boot.length > 0 ? boot : @"—（没加载，先注销一次）",
                         window.length > 0 ? window : @"—",
                         hook.length > 0 ? hook : @"—",
                         last.length > 0 ? last : @"—",
                         pills.length > 0 ? pills : @"—",
                         (unsigned long)enabled.count,
                         enabledText];

    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"诊断信息"
                                                                   message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

@end
