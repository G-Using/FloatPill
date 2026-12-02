// FPCompat.h —— FloatPill 公共声明
#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>

#define FP_DOMAIN @"com.gusing.floatpill"
#define FP_VERSION @"0.4.0"

// 面板改设置后广播（Darwin notify）
#define FP_NOTIFY_SETTINGS "com.gusing.floatpill/settings"
// 面板「发送测试胶囊」
#define FP_NOTIFY_TEST "com.gusing.floatpill/test"
// 面板「清除全部胶囊」
#define FP_NOTIFY_CLEAR "com.gusing.floatpill/clear"

NSUserDefaults *FPDefaults(void);
BOOL FPBool(NSString *key, BOOL fallback);
double FPDouble(NSString *key, double fallback);
BOOL FPIsAppEnabled(NSString *bundleID);
void FPPostDarwin(const char *name);

// 面板「诊断信息」用的落盘字段（内容没变不写盘）
void FPWriteDiag(NSString *key, NSString *value);

// 返回 YES 表示「这条通知已用胶囊接管，是否吞掉系统横幅由调用方决定」
BOOL FPHandleNotificationRequest(id request);

// 启动：注册跨进程通知 + 预热窗口（内部全部异步，不阻塞 dyld）
void FPSetupCore(void);

// 通知横幅入口是否存在（决定钩哪个方法、决定自检胶囊说什么）
BOOL FPNotificationEntryExists(void);
// 返回当前拿到的入口方法名，没有就返回 nil
NSString *FPNotificationEntryName(void);

#pragma mark - 通知动作执行（系统私有）

@protocol FPActionRunner <NSObject>
- (void)executeAction:(id)action
           fromOrigin:(NSString *)origin
             endpoint:(id)endpoint
       withParameters:(id)parameters
           completion:(void (^)(BOOL finished))completion;
@end

#pragma mark - UI 窗口（SpringBoard 进程）

@interface FPPillManager : NSObject
+ (instancetype)shared;
- (void)warmUp;
- (void)addNotificationForBundle:(NSString *)bundleID
                            icon:(UIImage *)icon
                           title:(NSString *)title
                          action:(id)action;
- (void)applySettings;
- (void)clearAll;
- (void)showTestPill;
// 自检胶囊：respring 后主动弹一个，用来确认 dylib 到底进了 SpringBoard 没有
- (void)showBootPill;
@end

#pragma mark - 私有 API 声明

@interface UIImage (FPAppIcon)
+ (UIImage *)_applicationIconImageForBundleIdentifier:(NSString *)bundleID
                                               format:(int)format
                                                scale:(CGFloat)scale;
@end

@interface UIApplication (FPLaunch)
- (void)launchApplicationWithIdentifier:(NSString *)identifier suspended:(BOOL)suspended;
@end

@interface NSObject (FPSBDestination)
- (void)_test_dismissNotificationRequest:(id)request;
@end
