// FPPillUI.m —— 贴在屏幕边缘的胶囊窗口
#import "FPCompat.h"
#import <QuartzCore/QuartzCore.h>

#pragma mark - 透明穿透容器

@interface FPPassthroughView : UIView
@end

@implementation FPPassthroughView

// 空白处返回 nil，让触摸穿透到下面的 App / 系统
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    if (hit == self) {
        return nil;
    }
    return hit;
}

@end

#pragma mark - 胶囊视图

@interface FPPillView : UIView
@property (nonatomic, copy) NSString *bundleID;
@property (nonatomic, strong) id action;
@property (nonatomic, assign) BOOL edgeRight;
@property (nonatomic, assign) BOOL showCount;
@property (nonatomic, assign) NSInteger count;
@property (nonatomic, copy) void (^onTap)(FPPillView *pill);
@property (nonatomic, copy) void (^onPan)(UIPanGestureRecognizer *gesture, FPPillView *pill);
@property (nonatomic, copy) void (^onLongPress)(FPPillView *pill);
- (instancetype)initWithBundleID:(NSString *)bundleID icon:(UIImage *)icon;
- (CGSize)desiredSize;
- (void)applyCount:(NSInteger)count showCount:(BOOL)showCount;
- (void)pulse;
@end

@implementation FPPillView {
    UIVisualEffectView *_blurView;
    UIImageView *_iconView;
    UILabel *_countLabel;
}

- (instancetype)initWithBundleID:(NSString *)bundleID icon:(UIImage *)icon {
    self = [super initWithFrame:CGRectMake(0, 0, 61, 36)];
    if (!self) {
        return nil;
    }
    _bundleID = [bundleID copy];
    _edgeRight = YES;
    _showCount = YES;
    _count = 1;

    self.backgroundColor = [UIColor clearColor];
    self.clipsToBounds = YES;

    _blurView = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterialDark]];
    _blurView.userInteractionEnabled = NO;
    _blurView.clipsToBounds = YES;
    [self addSubview:_blurView];

    _iconView = [[UIImageView alloc] initWithImage:icon];
    _iconView.contentMode = UIViewContentModeScaleAspectFill;
    _iconView.layer.cornerRadius = 7.0;
    _iconView.layer.cornerCurve = kCACornerCurveContinuous;
    _iconView.clipsToBounds = YES;
    _iconView.userInteractionEnabled = NO;
    [self addSubview:_iconView];

    _countLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    _countLabel.font = [UIFont systemFontOfSize:11.0 weight:UIFontWeightBold];
    _countLabel.textColor = [UIColor whiteColor];
    _countLabel.textAlignment = NSTextAlignmentCenter;
    _countLabel.adjustsFontSizeToFitWidth = YES;
    _countLabel.minimumScaleFactor = 0.7;
    _countLabel.userInteractionEnabled = NO;
    [self addSubview:_countLabel];

    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(_handleTap:)];
    [self addGestureRecognizer:tap];

    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(_handlePan:)];
    [self addGestureRecognizer:pan];

    UILongPressGestureRecognizer *longPress = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(_handleLongPress:)];
    longPress.minimumPressDuration = 0.55;
    [self addGestureRecognizer:longPress];

    [self applyCount:1 showCount:YES];
    [self updateCorners];
    return self;
}

- (void)setEdgeRight:(BOOL)edgeRight {
    _edgeRight = edgeRight;
    [self updateCorners];
    [self setNeedsLayout];
}

- (void)updateCorners {
    CGFloat radius = 18.0;
    self.layer.cornerRadius = radius;
    self.layer.cornerCurve = kCACornerCurveContinuous;
    if (_edgeRight) {
        self.layer.maskedCorners = kCALayerMinXMinYCorner | kCALayerMinXMaxYCorner;
    } else {
        self.layer.maskedCorners = kCALayerMaxXMinYCorner | kCALayerMaxXMaxYCorner;
    }
    _blurView.layer.cornerRadius = radius;
    _blurView.layer.cornerCurve = kCACornerCurveContinuous;
    _blurView.layer.maskedCorners = self.layer.maskedCorners;
}

- (CGSize)desiredSize {
    CGFloat width = 9.0 + 24.0 + 2.0 + (_showCount ? 20.0 : 0.0) + 6.0;
    return CGSizeMake(width, 36.0);
}

- (void)applyCount:(NSInteger)count showCount:(BOOL)showCount {
    _count = count;
    _showCount = showCount;
    if (count > 99) {
        _countLabel.text = @"99+";
    } else {
        _countLabel.text = [NSString stringWithFormat:@"%ld", (long)count];
    }
    _countLabel.hidden = !showCount;
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    _blurView.frame = self.bounds;
    CGFloat height = CGRectGetHeight(self.bounds);
    _iconView.frame = CGRectMake(9.0, (height - 24.0) / 2.0, 24.0, 24.0);
    _countLabel.frame = CGRectMake(35.0, 0.0, 20.0, height);
}

- (void)pulse {
    [UIView animateWithDuration:0.10 animations:^{
        self.transform = CGAffineTransformMakeScale(1.14, 1.14);
    } completion:^(BOOL finished) {
        [UIView animateWithDuration:0.22 delay:0 usingSpringWithDamping:0.6 initialSpringVelocity:0.4 options:UIViewAnimationOptionBeginFromCurrentState animations:^{
            self.transform = CGAffineTransformIdentity;
        } completion:nil];
    }];
}

- (void)_handleTap:(UITapGestureRecognizer *)gesture {
    if (gesture.state != UIGestureRecognizerStateRecognized) {
        return;
    }
    if (self.onTap) {
        self.onTap(self);
    }
}

- (void)_handlePan:(UIPanGestureRecognizer *)gesture {
    if (self.onPan) {
        self.onPan(gesture, self);
    }
}

- (void)_handleLongPress:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state != UIGestureRecognizerStateBegan) {
        return;
    }
    if (self.onLongPress) {
        self.onLongPress(self);
    }
}

@end

#pragma mark - 胶囊窗口

@interface FPPillWindow : UIWindow
@end

@implementation FPPillWindow
- (BOOL)canBecomeKeyWindow { return NO; }
- (BOOL)canBecomeFocused { return NO; }
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    if (hit == self) {
        return nil;
    }
    return hit;
}
@end

static UIWindowScene *FPActiveWindowScene(void) {
    UIApplication *application = [UIApplication sharedApplication];
    UIWindowScene *fallback = nil;
    for (UIScene *scene in application.connectedScenes) {
        if (![scene isKindOfClass:[UIWindowScene class]]) {
            continue;
        }
        UIWindowScene *windowScene = (UIWindowScene *)scene;
        if (windowScene.activationState == UISceneActivationStateForegroundActive) {
            return windowScene;
        }
        if (!fallback) {
            fallback = windowScene;
        }
    }
    if (fallback) {
        return fallback;
    }
    for (UIWindow *window in application.windows) {
        if (window.windowScene) {
            return window.windowScene;
        }
    }
    return nil;
}

static UIImage *FPIconForBundle(NSString *bundleID) {
    UIImage *icon = nil;
    @try {
        if ([[UIImage class] respondsToSelector:@selector(_applicationIconImageForBundleIdentifier:format:scale:)]) {
            icon = [UIImage _applicationIconImageForBundleIdentifier:bundleID
                                                             format:0
                                                              scale:[UIScreen mainScreen].scale];
        }
    } @catch (NSException *exception) {
        icon = nil;
    }
    if (!icon) {
        UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(48, 48)];
        icon = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
            [[UIColor colorWithWhite:0.35 alpha:1.0] setFill];
            [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, 48, 48) cornerRadius:11] fill];
        }];
    }
    return icon;
}

#pragma mark - 管理器

@interface FPPillManager ()
- (void)addNotificationForBundle:(NSString *)bundleID icon:(UIImage *)icon title:(NSString *)title action:(id)action force:(BOOL)force;
- (void)layoutPillsAnimated:(BOOL)animated;
- (void)dismissPill:(FPPillView *)pill;
@end

@implementation FPPillManager {
    FPPillWindow *_window;
    FPPassthroughView *_container;
    NSMutableArray<FPPillView *> *_pills;
    NSMutableDictionary<NSString *, NSNumber *> *_counts;
    NSMutableDictionary<NSString *, NSTimer *> *_timers;
    BOOL _edgeRight;
    CGFloat _baseY;
    CGFloat _dragOriginY;
}

+ (instancetype)shared {
    static FPPillManager *manager = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        manager = [[FPPillManager alloc] init];
    });
    return manager;
}

- (instancetype)init {
    self = [super init];
    if (!self) {
        return nil;
    }
    _pills = [NSMutableArray array];
    _counts = [NSMutableDictionary dictionary];
    _timers = [NSMutableDictionary dictionary];
    _edgeRight = !FPBool(@"edgeLeft", NO);
    _baseY = FPDouble(@"pillY", -1.0);
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(_orientationChanged:)
                                                 name:UIDeviceOrientationDidChangeNotification
                                               object:nil];
    return self;
}

#pragma mark 窗口

- (void)warmUp {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self warmUp];
        });
        return;
    }
    [self ensureWindow];
}

- (void)ensureWindow {
    if (_window) {
        return;
    }
    UIWindowScene *scene = FPActiveWindowScene();
    FPPillWindow *window = nil;
    if (scene) {
        window = [[FPPillWindow alloc] initWithWindowScene:scene];
    } else {
        window = [[FPPillWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    }
    window.frame = [UIScreen mainScreen].bounds;
    window.windowLevel = UIWindowLevelAlert + 120.0;
    window.backgroundColor = [UIColor clearColor];
    window.opaque = NO;
    window.hidden = YES;

    UIViewController *controller = [[UIViewController alloc] init];
    FPPassthroughView *container = [[FPPassthroughView alloc] initWithFrame:window.bounds];
    container.backgroundColor = [UIColor clearColor];
    container.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    controller.view = container;
    window.rootViewController = controller;

    _window = window;
    _container = container;

    FPWriteDiag(@"diagWindow", [NSString stringWithFormat:@"%@ · %.0f×%.0f",
                                scene ? @"scene" : @"noScene",
                                window.frame.size.width, window.frame.size.height]);
}

- (void)_orientationChanged:(NSNotification *)notification {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!self->_window) {
            return;
        }
        self->_window.frame = [UIScreen mainScreen].bounds;
        [self layoutPillsAnimated:NO];
    });
}

#pragma mark 对外接口

- (void)applySettings {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self applySettings];
        });
        return;
    }
    // 面板刚改完就发 Darwin 通知，先落盘再读，避免读到自己进程里的旧缓存
    [FPDefaults() synchronize];
    _edgeRight = !FPBool(@"edgeLeft", NO);

    if (!FPBool(@"enabled", YES)) {
        [self clearAll];
        return;
    }

    BOOL showCount = FPBool(@"showCount", YES);
    for (FPPillView *pill in _pills) {
        pill.edgeRight = _edgeRight;
        [pill applyCount:pill.count showCount:showCount];
    }
    [self layoutPillsAnimated:YES];
}

- (void)addNotificationForBundle:(NSString *)bundleID icon:(UIImage *)icon title:(NSString *)title action:(id)action {
    [self addNotificationForBundle:bundleID icon:icon title:title action:action force:NO];
}

- (void)addNotificationForBundle:(NSString *)bundleID icon:(UIImage *)icon title:(NSString *)title action:(id)action force:(BOOL)force {
    if (bundleID.length == 0) {
        return;
    }
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self addNotificationForBundle:bundleID icon:icon title:title action:action force:force];
        });
        return;
    }
    if (!FPBool(@"enabled", YES)) {
        return;
    }
    if (!force && !FPIsAppEnabled(bundleID)) {
        return;
    }
    [self ensureWindow];
    if (!_window) {
        return;
    }

    NSInteger count = [_counts[bundleID] integerValue] + 1;
    _counts[bundleID] = @(count);

    FPPillView *existing = nil;
    for (FPPillView *pill in _pills) {
        if ([pill.bundleID isEqualToString:bundleID]) {
            existing = pill;
            break;
        }
    }

    BOOL showCount = FPBool(@"showCount", YES);
    if (existing) {
        existing.action = action;
        [existing applyCount:count showCount:showCount];
        [existing pulse];
        [_pills removeObject:existing];
        [_pills insertObject:existing atIndex:0];
    } else {
        UIImage *iconImage = icon ? icon : FPIconForBundle(bundleID);
        FPPillView *pill = [[FPPillView alloc] initWithBundleID:bundleID icon:iconImage];
        pill.edgeRight = _edgeRight;
        pill.action = action;
        __weak typeof(self) weakSelf = self;
        pill.onTap = ^(FPPillView *target) {
            [weakSelf _handleTapOnPill:target];
        };
        pill.onPan = ^(UIPanGestureRecognizer *gesture, FPPillView *target) {
            [weakSelf _handlePan:gesture onPill:target];
        };
        pill.onLongPress = ^(FPPillView *target) {
            [weakSelf dismissPill:target];
        };
        [pill applyCount:count showCount:showCount];
        [_pills insertObject:pill atIndex:0];
        [_container addSubview:pill];

        CGSize size = [pill desiredSize];
        CGRect bounds = _container.bounds;
        CGFloat startX = _edgeRight ? (CGRectGetWidth(bounds) - size.width - 1.0) : 1.0;
        pill.frame = CGRectMake(startX, [self currentBaseY], size.width, size.height);
        pill.alpha = 0.0;
    }

    while (_pills.count > 5) {
        FPPillView *last = [_pills lastObject];
        [_pills removeObject:last];
        [_counts removeObjectForKey:last.bundleID];
        [_timers[last.bundleID] invalidate];
        [_timers removeObjectForKey:last.bundleID];
        [last removeFromSuperview];
    }

    _window.hidden = NO;
    [self layoutPillsAnimated:YES];
    [self scheduleAutoHideForBundle:bundleID];
    FPWriteDiag(@"diagPills", [NSString stringWithFormat:@"%lu", (unsigned long)_pills.count]);

    for (FPPillView *pill in _pills) {
        if (pill.alpha < 1.0) {
            [UIView animateWithDuration:0.24 animations:^{
                pill.alpha = 1.0;
            }];
        }
    }
}

- (void)clearAll {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self clearAll];
        });
        return;
    }
    for (NSTimer *timer in _timers.allValues) {
        [timer invalidate];
    }
    [_timers removeAllObjects];
    [_counts removeAllObjects];
    for (FPPillView *pill in _pills) {
        [self _animateOutPill:pill];
    }
    [_pills removeAllObjects];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.24 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        if (self->_pills.count == 0 && self->_window) {
            self->_window.hidden = YES;
        }
    });
}

- (void)showTestPill {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self showTestPill];
        });
        return;
    }
    NSString *bundleID = [FPDefaults() stringForKey:@"testBundleID"];
    if (bundleID.length == 0) {
        bundleID = @"com.tencent.xin";
    }
    [self addNotificationForBundle:bundleID icon:nil title:@"测试消息" action:nil force:YES];
}

// 自检胶囊：SpringBoard 加载完插件主动弹一个，8 秒后自己消失。
// 作用是把「插件到底有没有被注入」变成肉眼可见的事实 —— 不用再靠面板猜。
- (void)showBootPill {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self showBootPill];
        });
        return;
    }
    if (!FPBool(@"bootToast", YES)) {
        return;
    }
    BOOL hasEntry = FPNotificationEntryExists();
    NSString *title = hasEntry
        ? [NSString stringWithFormat:@"就绪 v%@", FP_VERSION]
        : [NSString stringWithFormat:@"v%@ 入口缺失", FP_VERSION];
    // 借用「设置」的图标，一眼能认出是插件弹的
    [self addNotificationForBundle:@"com.apple.Preferences" icon:nil title:title action:nil force:YES];
}

#pragma mark 交互

- (void)_handleTapOnPill:(FPPillView *)pill {
    NSString *bundleID = [pill.bundleID copy];
    id action = pill.action;
    [self cancelAutoHideForBundle:bundleID];
    [self dismissPill:pill];
    [self _openBundle:bundleID action:action];
}

- (void)_openBundle:(NSString *)bundleID action:(id)action {
    if (bundleID.length == 0) {
        return;
    }
    if (FPBool(@"jumpToChat", YES) && action) {
        id runner = nil;
        @try {
            runner = [action valueForKey:@"actionRunner"];
        } @catch (NSException *exception) {
            runner = nil;
        }
        if (runner && [runner respondsToSelector:@selector(executeAction:fromOrigin:endpoint:withParameters:completion:)]) {
            id parameters = nil;
            @try {
                id value = [action valueForKey:@"behaviorParameters"];
                if ([value isKindOfClass:[NSDictionary class]]) {
                    parameters = value;
                }
            } @catch (NSException *exception) {
                parameters = nil;
            }
            [(id<FPActionRunner>)runner executeAction:action
                                           fromOrigin:@"BulletinDestinationBanner"
                                             endpoint:nil
                                       withParameters:parameters
                                           completion:^(BOOL finished) {
            }];
            return;
        }
    }
    [self _launchBundle:bundleID];
}

- (void)_launchBundle:(NSString *)bundleID {
    UIApplication *application = [UIApplication sharedApplication];
    if ([application respondsToSelector:@selector(launchApplicationWithIdentifier:suspended:)]) {
        [application launchApplicationWithIdentifier:bundleID suspended:NO];
        return;
    }
    Class workspaceClass = NSClassFromString(@"LSApplicationWorkspace");
    if (workspaceClass) {
        id workspace = [workspaceClass performSelector:@selector(defaultWorkspace)];
        if ([workspace respondsToSelector:@selector(openApplicationWithBundleID:)]) {
            [workspace performSelector:@selector(openApplicationWithBundleID:) withObject:bundleID];
        }
    }
}

- (void)_handlePan:(UIPanGestureRecognizer *)gesture onPill:(FPPillView *)pill {
    CGPoint translation = [gesture translationInView:_container];
    if (gesture.state == UIGestureRecognizerStateBegan) {
        _dragOriginY = [self currentBaseY];
        [self cancelAutoHideForBundle:pill.bundleID];
        [UIView animateWithDuration:0.12 animations:^{
            pill.transform = CGAffineTransformMakeScale(1.07, 1.07);
        }];
        return;
    }
    if (gesture.state == UIGestureRecognizerStateChanged) {
        _baseY = _dragOriginY + translation.y;
        [self layoutPillsAnimated:NO];
        return;
    }
    // Ended / Cancelled / Failed
    [UIView animateWithDuration:0.16 animations:^{
        pill.transform = CGAffineTransformIdentity;
    }];
    CGFloat centerX = pill.center.x;
    _edgeRight = centerX > CGRectGetWidth(_container.bounds) / 2.0;
    NSUserDefaults *defaults = FPDefaults();
    [defaults setBool:!_edgeRight forKey:@"edgeLeft"];

    CGFloat minY = 70.0;
    CGFloat maxY = CGRectGetHeight(_container.bounds) - 80.0 - (_pills.count * 44.0);
    if (maxY < minY) {
        maxY = minY;
    }
    if (_baseY < minY) {
        _baseY = minY;
    }
    if (_baseY > maxY) {
        _baseY = maxY;
    }
    [defaults setDouble:_baseY forKey:@"pillY"];
    [defaults synchronize];

    for (FPPillView *item in _pills) {
        item.edgeRight = _edgeRight;
    }
    [self layoutPillsAnimated:YES];
    [self scheduleAutoHideForBundle:pill.bundleID];
}

- (void)dismissPill:(FPPillView *)pill {
    if (!pill) {
        return;
    }
    NSString *bundleID = [pill.bundleID copy];
    [_timers[bundleID] invalidate];
    [_timers removeObjectForKey:bundleID];
    [_counts removeObjectForKey:bundleID];
    [_pills removeObject:pill];
    [self _animateOutPill:pill];
    void (^relayout)(void) = ^{
        if (self->_pills.count == 0) {
            self->_window.hidden = YES;
        } else {
            [self layoutPillsAnimated:YES];
        }
    };
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.18 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), relayout);
}

- (void)_animateOutPill:(FPPillView *)pill {
    [UIView animateWithDuration:0.2 animations:^{
        pill.alpha = 0.0;
        pill.transform = CGAffineTransformMakeScale(0.82, 0.82);
    } completion:^(BOOL finished) {
        [pill removeFromSuperview];
    }];
}

#pragma mark 布局

- (CGFloat)currentBaseY {
    if (_baseY > 0) {
        return _baseY;
    }
    CGFloat height = _container ? CGRectGetHeight(_container.bounds) : CGRectGetHeight([UIScreen mainScreen].bounds);
    _baseY = floor(height * 0.5) - 18.0;
    return _baseY;
}

- (void)layoutPillsAnimated:(BOOL)animated {
    if (!_window || !_container) {
        return;
    }
    CGRect bounds = _container.bounds;
    CGFloat width = CGRectGetWidth(bounds);
    CGFloat startY = [self currentBaseY];

    void (^animations)(void) = ^{
        CGFloat cursor = startY;
        for (FPPillView *pill in self->_pills) {
            pill.edgeRight = self->_edgeRight;
            CGSize size = [pill desiredSize];
            CGFloat x = self->_edgeRight ? (width - size.width - 1.0) : 1.0;
            // 用 bounds + center 而不是 frame：胶囊脉冲动画期间 transform 非单位矩阵
            pill.bounds = CGRectMake(0.0, 0.0, size.width, size.height);
            pill.center = CGPointMake(x + size.width / 2.0, cursor + size.height / 2.0);
            cursor += size.height + 8.0;
        }
    };

    if (animated) {
        [UIView animateWithDuration:0.32 delay:0 usingSpringWithDamping:0.86 initialSpringVelocity:0.2 options:UIViewAnimationOptionBeginFromCurrentState animations:animations completion:nil];
    } else {
        animations();
    }
}

#pragma mark 自动消失

- (void)scheduleAutoHideForBundle:(NSString *)bundleID {
    double seconds = FPDouble(@"autoHide", 8.0);
    [self cancelAutoHideForBundle:bundleID];
    if (seconds <= 0.1) {
        return;
    }
    __weak typeof(self) weakSelf = self;
    NSTimer *timer = [NSTimer scheduledTimerWithTimeInterval:seconds repeats:NO block:^(NSTimer *innerTimer) {
        FPPillManager *strongSelf = weakSelf;
        if (!strongSelf) {
            return;
        }
        for (FPPillView *pill in [strongSelf->_pills copy]) {
            if ([pill.bundleID isEqualToString:bundleID]) {
                [strongSelf dismissPill:pill];
                break;
            }
        }
    }];
    _timers[bundleID] = timer;
}

- (void)cancelAutoHideForBundle:(NSString *)bundleID {
    NSTimer *timer = _timers[bundleID];
    if (timer) {
        [timer invalidate];
        [_timers removeObjectForKey:bundleID];
    }
}

@end
