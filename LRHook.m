// LRHook — Lordrush (com.s01.global) 1.11.6 运行时面板
// Unity 2022.3 IL2CPP + Entitas ECS
//
// 思路（见 docs/逆向报告.md）：
//   HP / ATK / BattleTimeScale 都是 Entitas 组件（普通 C# 类），FindObjectsOfType 找不到。
//   正确入口：Contexts → TDGameContext → GetEntities() → 逐个实体看阵营，
//   调游戏自己的 ReplaceHP / ReplaceATK / ReplaceBattleTimeScale 改值。
//   全部在主线程（Unity 主循环所在线程）用 1 秒定时器执行，不另起线程碰 ECS。
//
// 未上机测试。日志：App 沙盒 Documents/LRHook.log

#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <dlfcn.h>

// ============ 日志 ============
static NSString *gLogPath = nil;
static void lrlog(NSString *fmt, ...) NS_FORMAT_FUNCTION(1, 2);
static void lrlog(NSString *fmt, ...) {
    va_list ap; va_start(ap, fmt);
    NSString *s = [[NSString alloc] initWithFormat:fmt arguments:ap];
    va_end(ap);
    NSLog(@"[LRHook] %@", s);
    if (!gLogPath) return;
    static NSDateFormatter *df = nil;
    if (!df) { df = [NSDateFormatter new]; df.dateFormat = @"HH:mm:ss.SSS"; }
    NSString *line = [NSString stringWithFormat:@"%@ %@\n", [df stringFromDate:[NSDate date]], s];
    NSFileHandle *h = [NSFileHandle fileHandleForWritingAtPath:gLogPath];
    if (!h) { [line writeToFile:gLogPath atomically:NO encoding:NSUTF8StringEncoding error:nil]; return; }
    [h seekToEndOfFile];
    [h writeData:[line dataUsingEncoding:NSUTF8StringEncoding]];
    [h closeFile];
}

// ============ il2cpp API ============
#define IL_API(ret, name, ...) typedef ret (*name##_t)(__VA_ARGS__); static name##_t name;
IL_API(void *, il2cpp_domain_get, void)
IL_API(void **, il2cpp_domain_get_assemblies, void *, size_t *)
IL_API(void *, il2cpp_assembly_get_image, void *)
IL_API(size_t, il2cpp_image_get_class_count, void *)
IL_API(void *, il2cpp_image_get_class, void *, size_t)
IL_API(const char *, il2cpp_class_get_name, void *)
IL_API(const char *, il2cpp_class_get_namespace, void *)
IL_API(void *, il2cpp_class_get_parent, void *)
IL_API(void *, il2cpp_class_get_fields, void *, void **)
IL_API(void *, il2cpp_class_get_methods, void *, void **)
IL_API(void *, il2cpp_class_get_field_from_name, void *, const char *)
IL_API(void *, il2cpp_class_get_method_from_name, void *, const char *, int)
IL_API(const char *, il2cpp_field_get_name, void *)
IL_API(size_t, il2cpp_field_get_offset, void *)
IL_API(void *, il2cpp_field_get_type, void *)
IL_API(void, il2cpp_field_get_value, void *, void *, void *)
IL_API(char *, il2cpp_type_get_name, void *)
IL_API(const char *, il2cpp_method_get_name, void *)
IL_API(uint32_t, il2cpp_method_get_param_count, void *)
IL_API(void *, il2cpp_object_get_class, void *)
IL_API(void *, il2cpp_runtime_invoke, void *, void *, void **, void **)
IL_API(void *, il2cpp_thread_attach, void *)
IL_API(void *, il2cpp_object_unbox, void *)
IL_API(void, il2cpp_field_static_get_value, void *, void *)

static void *find_sym(const char *name) {
    void *p = dlsym(RTLD_DEFAULT, name);
    if (p) return p;
    static void *h = NULL;
    if (!h) {
        // UnityFramework 由主程序链接，正常此时已在内存，按 image 名找句柄
        Dl_info info;
        if (dladdr((void *)&find_sym, &info) && info.dli_fname) {
            NSString *dir = [@(info.dli_fname) stringByDeletingLastPathComponent];
            NSString *p2 = [dir stringByAppendingPathComponent:@"UnityFramework.framework/UnityFramework"];
            h = dlopen(p2.fileSystemRepresentation, RTLD_LAZY | RTLD_NOLOAD);
        }
        if (!h) {
            NSString *p3 = [NSBundle.mainBundle.privateFrameworksPath
                            stringByAppendingPathComponent:@"UnityFramework.framework/UnityFramework"];
            h = dlopen(p3.fileSystemRepresentation, RTLD_LAZY | RTLD_NOLOAD);
        }
    }
    return h ? dlsym(h, name) : NULL;
}

static BOOL gApiOK = NO;
static BOOL load_api(void) {
    if (gApiOK) return YES;
#define L(n) n = (n##_t)find_sym(#n); if (!n) { lrlog(@"缺符号 %s", #n); return NO; }
    L(il2cpp_domain_get) L(il2cpp_domain_get_assemblies) L(il2cpp_assembly_get_image)
    L(il2cpp_image_get_class_count) L(il2cpp_image_get_class) L(il2cpp_class_get_name)
    L(il2cpp_class_get_namespace) L(il2cpp_class_get_parent) L(il2cpp_class_get_fields)
    L(il2cpp_class_get_methods) L(il2cpp_class_get_field_from_name) L(il2cpp_class_get_method_from_name)
    L(il2cpp_field_get_name) L(il2cpp_field_get_offset) L(il2cpp_field_get_type) L(il2cpp_field_get_value)
    L(il2cpp_type_get_name) L(il2cpp_method_get_name) L(il2cpp_method_get_param_count)
    L(il2cpp_object_get_class) L(il2cpp_runtime_invoke) L(il2cpp_thread_attach) L(il2cpp_object_unbox)
    L(il2cpp_field_static_get_value)
#undef L
    gApiOK = YES;
    lrlog(@"il2cpp API 就绪");
    return YES;
}

static void *find_class(const char *ns, const char *name) {
    void *dom = il2cpp_domain_get();
    if (!dom) return NULL;
    size_t n = 0;
    void **asms = il2cpp_domain_get_assemblies(dom, &n);
    for (size_t i = 0; asms && i < n; i++) {
        void *img = il2cpp_assembly_get_image(asms[i]);
        if (!img) continue;
        size_t cc = il2cpp_image_get_class_count(img);
        for (size_t k = 0; k < cc; k++) {
            void *c = il2cpp_image_get_class(img, k);
            if (!c) continue;
            const char *cn = il2cpp_class_get_name(c);
            if (!cn || strcmp(cn, name)) continue;
            const char *cs = il2cpp_class_get_namespace(c);
            if (strcmp(cs ? cs : "", ns)) continue;
            return c;
        }
    }
    return NULL;
}

static void *invoke(void *method, void *obj, void **args) {
    if (!method) return NULL;
    void *exc = NULL;
    void *r = il2cpp_runtime_invoke(method, obj, args, &exc);
    if (exc) { lrlog(@"托管异常 %s", il2cpp_method_get_name(method)); return NULL; }
    return r;
}

static BOOL unbox_bool(void *boxed) {
    return boxed ? *(uint8_t *)il2cpp_object_unbox(boxed) != 0 : NO;
}

static void *field_obj_by_name(void *obj, const char *name) {
    if (!obj) return NULL;
    for (void *k = il2cpp_object_get_class(obj); k; k = il2cpp_class_get_parent(k)) {
        void *f = il2cpp_class_get_field_from_name(k, name);
        if (f) { void *v = NULL; il2cpp_field_get_value(obj, f, &v); return v; }
    }
    return NULL;
}

static void *field_obj_by_type(void *obj, const char *typeSuffix) {
    if (!obj) return NULL;
    void *k = il2cpp_object_get_class(obj);
    void *it = NULL, *f;
    while ((f = il2cpp_class_get_fields(k, &it))) {
        char *tn = il2cpp_type_get_name(il2cpp_field_get_type(f));
        BOOL hit = tn && strstr(tn, typeSuffix) != NULL;
        if (hit) { void *v = NULL; il2cpp_field_get_value(obj, f, &v); if (v) return v; }
    }
    return NULL;
}

// 读静态字段（不调单例 getter，避免 getter 在没有实例时自己 new 一个）
static void *static_obj(void *k, const char *name) {
    if (!k) return NULL;
    void *f = il2cpp_class_get_field_from_name(k, name);
    if (!f) return NULL;
    void *v = NULL; il2cpp_field_static_get_value(f, &v);
    return v;
}

static void dump_class(void *k, const char *tag) {
    if (!k) { lrlog(@"%s: 类为空", tag); return; }
    lrlog(@"== %s %s.%s", tag, il2cpp_class_get_namespace(k), il2cpp_class_get_name(k));
    void *it = NULL, *f;
    while ((f = il2cpp_class_get_fields(k, &it)))
        lrlog(@"  F %s : %s +0x%zx", il2cpp_field_get_name(f),
              il2cpp_type_get_name(il2cpp_field_get_type(f)), il2cpp_field_get_offset(f));
    it = NULL; void *m; int cnt = 0;
    while ((m = il2cpp_class_get_methods(k, &it)) && cnt++ < 60)
        lrlog(@"  M %s(%u)", il2cpp_method_get_name(m), il2cpp_method_get_param_count(m));
}

// ============ 设置 ============
// 我方血量: 0 原版 / 1 锁满血 / 2 5倍 / 3 10倍
// 我方攻击: 0 原版 / 1 2倍 / 2 5倍 / 3 10倍
// 敌人血量: 0 原版 / 1 残血(1)
// 战斗速度: 0 原版 / 1 1.5倍 / 2 2倍 / 3 3倍
static BOOL gOn = YES;
static NSInteger gHPMode, gAtkMode, gEnemyMode, gSpeedMode;
static const int kAtkMul[] = {1, 2, 5, 10};
static const int kHPMul[] = {1, 1, 5, 10};
static const float kSpeed[] = {1.0f, 1.5f, 2.0f, 3.0f};

static void load_prefs(void) {
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    gOn = [d objectForKey:@"lrhook.on"] ? [d boolForKey:@"lrhook.on"] : YES;
    gHPMode = [d integerForKey:@"lrhook.hp"];
    gAtkMode = [d integerForKey:@"lrhook.atk"];
    gEnemyMode = [d integerForKey:@"lrhook.enemy"];
    gSpeedMode = [d integerForKey:@"lrhook.speed"];
}
static void save_prefs(void) {
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    [d setBool:gOn forKey:@"lrhook.on"];
    [d setInteger:gHPMode forKey:@"lrhook.hp"];
    [d setInteger:gAtkMode forKey:@"lrhook.atk"];
    [d setInteger:gEnemyMode forKey:@"lrhook.enemy"];
    [d setInteger:gSpeedMode forKey:@"lrhook.speed"];
}

// ============ ECS ============
static void *gContextsCls, *gLoopHolderCls, *gEntityCls;
static void *mHasCamp, *mCamp, *mHasHP, *mHP, *mReplaceHP, *mHasATK, *mATK, *mReplaceATK,
            *mHasTS, *mTS, *mReplaceTS, *mIsDie;
static size_t gCampValueOff = 0x10;
static int gSelfCamp = 1;          // UnitCampEnum: eUC_None=0, eUC_Self=1, eUC_Enemy=2（按声明顺序推断）
static BOOL gReady = NO, gDumped = NO;
static float gOrigSpeed = -1;
static NSInteger gLastHP = 0, gLastAtk = 0;
static NSString *gStatus = @"等待游戏初始化";

static void *M(void *k, const char *n, int argc) {
    void *m = il2cpp_class_get_method_from_name(k, n, argc);
    if (!m) lrlog(@"缺方法 %s/%d", n, argc);
    return m;
}

static BOOL resolve(void) {
    if (gReady) return YES;
    if (!load_api()) return NO;
    void *dom = il2cpp_domain_get();
    if (!dom) return NO;
    il2cpp_thread_attach(dom);
    gEntityCls = find_class("Entitas", "TDGameEntity");
    if (!gEntityCls) return NO;   // Assembly-CSharp 还没装好
    gContextsCls = find_class("Entitas", "Contexts");
    gLoopHolderCls = find_class("CenturyGame.TowerDefense", "LaunchTDBattleScene");
    void *campCls = find_class("CenturyGame.TowerDefense", "Camp");
    if (campCls) {
        void *f = il2cpp_class_get_field_from_name(campCls, "value");
        if (f) gCampValueOff = il2cpp_field_get_offset(f);
    }
    void *E = gEntityCls;
    mHasCamp = M(E, "get_hasCamp", 0);  mCamp = M(E, "get_camp", 0);
    mHasHP = M(E, "get_hasHP", 0);      mHP = M(E, "get_hP", 0);       mReplaceHP = M(E, "ReplaceHP", 4);
    mHasATK = M(E, "get_hasATK", 0);    mATK = M(E, "get_aTK", 0);     mReplaceATK = M(E, "ReplaceATK", 2);
    mHasTS = M(E, "get_hasBattleTimeScale", 0); mTS = M(E, "get_battleTimeScale", 0);
    mReplaceTS = M(E, "ReplaceBattleTimeScale", 1);
    mIsDie = M(E, "get_isDie", 0);
    if (!mHasCamp || !mCamp || !mHasHP || !mHP || !mReplaceHP) return NO;
    gReady = YES;
    lrlog(@"ECS 方法就绪 camp.value@+0x%zx", gCampValueOff);
    return YES;
}

// 拿当前战斗的 TDGameContext：先走战斗场景 → 主循环 → m_gamePools，再退回 Contexts.sharedInstance
static void *current_td_context(void) {
    void *contexts = NULL;
    void *launch = static_obj(gLoopHolderCls, "_instance");
    void *loop = field_obj_by_name(launch, "m_baseTdGameMainLoop");
    contexts = field_obj_by_name(loop, "m_gamePools");
    if (!contexts) contexts = static_obj(gContextsCls, "_sharedInstance");
    if (!gDumped && loop) {
        gDumped = YES;
        dump_class(il2cpp_object_get_class(loop), "主循环");
        if (contexts) dump_class(il2cpp_object_get_class(contexts), "Contexts");
        if (gContextsCls) dump_class(gContextsCls, "Entitas.Contexts");
    }
    if (!contexts) return NULL;
    // 字段类型名以 TDGameContext 结尾的那个就是
    return field_obj_by_type(contexts, "TDGameContext");
}

static int32_t *hp_fields(void *e) {   // value, last, maxHp, oriMaxHp
    void *c = invoke(mHP, e, NULL);
    return c ? (int32_t *)((char *)c + 0x10) : NULL;
}

static void set_hp(void *e, int32_t v, int32_t last, int32_t mx, int32_t ori) {
    void *a[4] = {&v, &last, &mx, &ori};
    invoke(mReplaceHP, e, a);
}

static void tick(void) {
    if (!resolve()) { gStatus = @"等待游戏初始化"; return; }
    void *ctx = current_td_context();
    if (!ctx) { gStatus = @"未进战斗"; return; }
    void *mGet = il2cpp_class_get_method_from_name(il2cpp_object_get_class(ctx), "GetEntities", 0);
    void *arr = invoke(mGet, ctx, NULL);
    if (!arr) { gStatus = @"取实体失败"; return; }
    size_t n = *(size_t *)((char *)arr + 0x18);
    void **ents = (void **)((char *)arr + 0x20);
    int nSelf = 0, enemy = 0;
    int campSeen[4] = {0};
    // 只在从“改过”切回“原版/关闭”的那一轮还原一次，平时不碰（避免把游戏自己的增益抹掉）
    NSInteger effHP = gOn ? gHPMode : 0, effAtk = gOn ? gAtkMode : 0;
    BOOL restoreHP = effHP == 0 && gLastHP != 0;
    BOOL restoreAtk = effAtk == 0 && gLastAtk != 0;
    for (size_t i = 0; i < n && i < 4096; i++) {
        void *e = ents[i];
        if (!e) continue;
        // 战斗速度组件挂在战场实体上
        if (mHasTS && unbox_bool(invoke(mHasTS, e, NULL))) {
            void *ts = invoke(mTS, e, NULL);
            float cur = ts ? *(float *)((char *)ts + 0x10) : 1.0f;
            float want = cur;
            if (gOn && gSpeedMode > 0) {
                if (gOrigSpeed < 0) gOrigSpeed = cur;
                want = kSpeed[gSpeedMode];
            } else if (gOrigSpeed > 0) {
                want = gOrigSpeed; gOrigSpeed = -1;
            }
            if (ts && fabsf(cur - want) > 0.001f) { void *a[1] = {&want}; invoke(mReplaceTS, e, a); }
        }
        if (!unbox_bool(invoke(mHasCamp, e, NULL)) || !unbox_bool(invoke(mHasHP, e, NULL))) continue;
        if (mIsDie && unbox_bool(invoke(mIsDie, e, NULL))) continue;
        void *camp = invoke(mCamp, e, NULL);
        if (!camp) continue;
        int c = *(int32_t *)((char *)camp + gCampValueOff);
        if (c >= 0 && c < 4) campSeen[c]++;
        int32_t *h = hp_fields(e);
        if (!h || h[0] <= 0) continue;
        if (c == gSelfCamp) {
            nSelf++;
            int32_t ori = h[3] > 0 ? h[3] : h[2];
            if (restoreHP) {
                if (h[2] != ori) set_hp(e, MIN(h[0], ori), h[1], ori, h[3]);
            } else if (effHP == 1) {
                if (h[0] < h[2]) set_hp(e, h[2], h[1], h[2], h[3]);
            } else if (effHP >= 2) {
                int64_t want = (int64_t)ori * kHPMul[gHPMode];
                if (want > INT32_MAX) want = INT32_MAX;
                if (h[2] != want) {
                    int64_t v = h[2] > 0 ? (int64_t)h[0] * want / h[2] : want;
                    set_hp(e, (int32_t)v, h[1], (int32_t)want, h[3]);
                }
            }
            if (mHasATK && unbox_bool(invoke(mHasATK, e, NULL))) {
                void *atk = invoke(mATK, e, NULL);
                int32_t *a = atk ? (int32_t *)((char *)atk + 0x10) : NULL;   // value, oriValue
                if (a && a[1] > 0) {
                    int64_t want = effAtk == 0 ? a[1] : (int64_t)a[1] * kAtkMul[effAtk];
                    if (want > INT32_MAX) want = INT32_MAX;
                    BOOL touch = restoreAtk || effAtk > 0;
                    if (touch && a[0] != want) {
                        int32_t v = (int32_t)want, o = a[1];
                        void *args[2] = {&v, &o};
                        invoke(mReplaceATK, e, args);
                    }
                }
            }
        } else if (c != 0) {
            enemy++;
            if (gOn && gEnemyMode == 1 && h[0] > 1) set_hp(e, 1, h[1], h[2], h[3]);
        }
    }
    gLastHP = effHP;
    gLastAtk = effAtk;
    gStatus = [NSString stringWithFormat:@"战斗中 · 我方 %d · 敌方 %d", nSelf, enemy];
    static int logged = 0;
    if (logged < 3 && n > 0) {
        logged++;
        lrlog(@"实体 %zu，阵营分布 0:%d 1:%d 2:%d 3:%d", n, campSeen[0], campSeen[1], campSeen[2], campSeen[3]);
    }
}

// ============ UI ============
static UIColor *brand(void) { return [UIColor colorWithRed:0.95 green:0.68 blue:0.24 alpha:1]; }

@interface LRPassWindow : UIWindow
@end
@implementation LRPassWindow
- (UIView *)hitTest:(CGPoint)p withEvent:(UIEvent *)e {
    UIView *v = [super hitTest:p withEvent:e];
    return (v == self || v == self.rootViewController.view) ? nil : v;
}
@end

@interface LRPanel : UIViewController
@property (nonatomic, strong) UIVisualEffectView *card;
@property (nonatomic, strong) UIButton *ball;
@property (nonatomic, strong) UILabel *status;
@property (nonatomic, strong) UISwitch *master;
@property (nonatomic, strong) NSArray<UISegmentedControl *> *segs;
@end

@implementation LRPanel
- (UILabel *)label:(NSString *)t size:(CGFloat)s weight:(UIFontWeight)w color:(UIColor *)c {
    UILabel *l = [UILabel new];
    l.text = t; l.font = [UIFont systemFontOfSize:s weight:w]; l.textColor = c;
    l.translatesAutoresizingMaskIntoConstraints = NO;
    return l;
}

- (UISegmentedControl *)seg:(NSArray *)items value:(NSInteger)v tag:(NSInteger)tag {
    UISegmentedControl *s = [[UISegmentedControl alloc] initWithItems:items];
    s.selectedSegmentIndex = v; s.tag = tag;
    s.selectedSegmentTintColor = brand();
    [s setTitleTextAttributes:@{NSForegroundColorAttributeName: UIColor.whiteColor,
                                NSFontAttributeName: [UIFont systemFontOfSize:13 weight:UIFontWeightMedium]}
                     forState:UIControlStateNormal];
    [s setTitleTextAttributes:@{NSForegroundColorAttributeName: UIColor.blackColor,
                                NSFontAttributeName: [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold]}
                     forState:UIControlStateSelected];
    [s addTarget:self action:@selector(segChanged:) forControlEvents:UIControlEventValueChanged];
    s.translatesAutoresizingMaskIntoConstraints = NO;
    return s;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.clearColor;
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    CGRect sb = UIScreen.mainScreen.bounds;

    // 悬浮球
    UIButton *ball = [UIButton buttonWithType:UIButtonTypeCustom];
    ball.frame = CGRectMake(12, sb.size.height * 0.45, 52, 52);
    UIVisualEffectView *bg = [[UIVisualEffectView alloc] initWithEffect:
                              [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterialDark]];
    bg.frame = ball.bounds; bg.userInteractionEnabled = NO;
    bg.layer.cornerRadius = 26; bg.clipsToBounds = YES;
    bg.contentView.backgroundColor = [brand() colorWithAlphaComponent:0.35];
    [ball addSubview:bg];
    UILabel *bl = [[UILabel alloc] initWithFrame:ball.bounds];
    bl.text = @"LR"; bl.textAlignment = NSTextAlignmentCenter;
    bl.font = [UIFont systemFontOfSize:17 weight:UIFontWeightBold]; bl.textColor = UIColor.whiteColor;
    [ball addSubview:bl];
    ball.layer.cornerRadius = 26;
    ball.layer.borderWidth = 0.75; ball.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.35].CGColor;
    ball.layer.shadowColor = UIColor.blackColor.CGColor; ball.layer.shadowOpacity = 0.3;
    ball.layer.shadowRadius = 8; ball.layer.shadowOffset = CGSizeMake(0, 3);
    [ball addTarget:self action:@selector(toggle) forControlEvents:UIControlEventTouchUpInside];
    [ball addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(drag:)]];
    [self.view addSubview:ball];
    self.ball = ball;

    // 面板
    CGFloat w = MIN(340, sb.size.width - 32);
    UIVisualEffectView *card = [[UIVisualEffectView alloc] initWithEffect:
                                [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark]];
    card.frame = CGRectMake((sb.size.width - w) / 2, 80, w, 380);
    card.layer.cornerRadius = 24; card.clipsToBounds = YES;
    card.layer.borderWidth = 0.75; card.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.18].CGColor;
    card.contentView.backgroundColor = [UIColor colorWithWhite:0 alpha:0.35];
    card.hidden = YES;
    [card addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(drag:)]];
    [self.view addSubview:card];
    self.card = card;
    UIView *cv = card.contentView;

    UILabel *title = [self label:@"Lordrush" size:20 weight:UIFontWeightBold color:UIColor.whiteColor];
    self.status = [self label:gStatus size:13 weight:UIFontWeightRegular color:[UIColor colorWithWhite:1 alpha:0.7]];
    self.master = [UISwitch new];
    self.master.on = gOn; self.master.onTintColor = brand();
    self.master.translatesAutoresizingMaskIntoConstraints = NO;
    [self.master addTarget:self action:@selector(masterChanged) forControlEvents:UIControlEventValueChanged];
    [cv addSubview:title]; [cv addSubview:self.status]; [cv addSubview:self.master];

    NSArray *rows = @[@[@"我方血量", @[@"原版", @"锁满血", @"5倍", @"10倍"], @(gHPMode)],
                      @[@"我方攻击", @[@"原版", @"2倍", @"5倍", @"10倍"], @(gAtkMode)],
                      @[@"敌人血量", @[@"原版", @"残血"], @(gEnemyMode)],
                      @[@"战斗速度", @[@"原版", @"1.5倍", @"2倍", @"3倍"], @(gSpeedMode)]];
    NSMutableArray *segs = [NSMutableArray array];
    UIView *prev = self.status;
    for (NSUInteger i = 0; i < rows.count; i++) {
        UILabel *l = [self label:rows[i][0] size:15 weight:UIFontWeightSemibold color:UIColor.whiteColor];
        UISegmentedControl *s = [self seg:rows[i][1] value:[rows[i][2] integerValue] tag:i];
        [cv addSubview:l]; [cv addSubview:s]; [segs addObject:s];
        [NSLayoutConstraint activateConstraints:@[
            [l.topAnchor constraintEqualToAnchor:prev.bottomAnchor constant:i == 0 ? 18 : 14],
            [l.leadingAnchor constraintEqualToAnchor:cv.leadingAnchor constant:20],
            [s.topAnchor constraintEqualToAnchor:l.bottomAnchor constant:8],
            [s.leadingAnchor constraintEqualToAnchor:cv.leadingAnchor constant:16],
            [s.trailingAnchor constraintEqualToAnchor:cv.trailingAnchor constant:-16],
            [s.heightAnchor constraintEqualToConstant:34]]];
        prev = s;
    }
    self.segs = segs;
    [NSLayoutConstraint activateConstraints:@[
        [title.topAnchor constraintEqualToAnchor:cv.topAnchor constant:18],
        [title.leadingAnchor constraintEqualToAnchor:cv.leadingAnchor constant:20],
        [self.master.centerYAnchor constraintEqualToAnchor:title.centerYAnchor],
        [self.master.trailingAnchor constraintEqualToAnchor:cv.trailingAnchor constant:-18],
        [self.status.topAnchor constraintEqualToAnchor:title.bottomAnchor constant:4],
        [self.status.leadingAnchor constraintEqualToAnchor:title.leadingAnchor],
        [self.status.trailingAnchor constraintEqualToAnchor:cv.trailingAnchor constant:-18]]];
    [self refreshEnabled];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    UIView *last = self.segs.lastObject;
    if (!last) return;
    CGRect f = self.card.frame;
    CGFloat h = CGRectGetMaxY(last.frame) + 20;
    if (fabs(f.size.height - h) > 0.5) { f.size.height = h; self.card.frame = f; }
}

- (void)refreshEnabled {
    for (UISegmentedControl *s in self.segs) { s.enabled = gOn; s.alpha = gOn ? 1 : 0.45; }
}
- (void)refreshStatus { self.status.text = gStatus; }
- (void)toggle {
    UISelectionFeedbackGenerator *g = [UISelectionFeedbackGenerator new]; [g selectionChanged];
    BOOL show = self.card.hidden;
    if (show) { self.card.hidden = NO; self.card.alpha = 0; self.card.transform = CGAffineTransformMakeScale(0.94, 0.94); }
    [UIView animateWithDuration:0.22 delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{
        self.card.alpha = show ? 1 : 0;
        self.card.transform = show ? CGAffineTransformIdentity : CGAffineTransformMakeScale(0.94, 0.94);
    } completion:^(BOOL done) { if (!show) self.card.hidden = YES; }];
}
- (void)drag:(UIPanGestureRecognizer *)p {
    UIView *v = p.view;
    CGPoint t = [p translationInView:self.view];
    CGRect b = self.view.bounds;
    CGPoint c = CGPointMake(v.center.x + t.x, v.center.y + t.y);
    c.x = MAX(v.bounds.size.width / 2, MIN(b.size.width - v.bounds.size.width / 2, c.x));
    c.y = MAX(v.bounds.size.height / 2, MIN(b.size.height - v.bounds.size.height / 2, c.y));
    v.center = c;
    [p setTranslation:CGPointZero inView:self.view];
}
- (void)masterChanged { gOn = self.master.on; save_prefs(); [self refreshEnabled]; }
- (void)segChanged:(UISegmentedControl *)s {
    UISelectionFeedbackGenerator *g = [UISelectionFeedbackGenerator new]; [g selectionChanged];
    NSInteger v = s.selectedSegmentIndex;
    switch (s.tag) {
        case 0: gHPMode = v; break;
        case 1: gAtkMode = v; break;
        case 2: gEnemyMode = v; break;
        case 3: gSpeedMode = v; break;
    }
    save_prefs();
}
@end

static UIWindow *gWin = nil;
static LRPanel *gVC = nil;

static void install_ui(void) {
    if (gWin) return;
    UIWindowScene *scene = nil;
    for (UIScene *s in UIApplication.sharedApplication.connectedScenes)
        if ([s isKindOfClass:UIWindowScene.class]) { scene = (UIWindowScene *)s; break; }
    if (!scene) { lrlog(@"还没有 UIWindowScene，稍后再试"); return; }
    gWin = [[LRPassWindow alloc] initWithWindowScene:scene];
    gWin.frame = scene.coordinateSpace.bounds;
    gWin.windowLevel = UIWindowLevelAlert + 10;
    gWin.backgroundColor = UIColor.clearColor;
    gVC = [LRPanel new];
    gWin.rootViewController = gVC;
    gWin.hidden = NO;
    lrlog(@"面板已显示");
}

static void start_timer(void) {
    static NSTimer *t = nil;
    if (t) return;
    t = [NSTimer scheduledTimerWithTimeInterval:1.0 repeats:YES block:^(NSTimer *timer) {
        @autoreleasepool {
            if (!gWin) install_ui();
            tick();
            [gVC refreshStatus];
        }
    }];
}

__attribute__((constructor))
static void LRHookInit(void) {
    NSString *doc = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    gLogPath = [doc stringByAppendingPathComponent:@"LRHook.log"];
    [[NSFileManager defaultManager] removeItemAtPath:gLogPath error:nil];
    [[NSString stringWithFormat:@"loaded at %@\n", [NSDate date]]
        writeToFile:[doc stringByAppendingPathComponent:@"lrhook_loaded.txt"]
         atomically:YES encoding:NSUTF8StringEncoding error:nil];
    lrlog(@"dylib 已加载");
#ifdef LR_PROBE_ONLY
    lrlog(@"探针版：不建窗口、不碰 il2cpp");
    return;
#endif
    if ([[NSFileManager defaultManager] fileExistsAtPath:[doc stringByAppendingPathComponent:@"lrhook_off"]]) {
        lrlog(@"Documents/lrhook_off 存在，本次不启动");
        return;
    }
    load_prefs();
    // 窗口和定时器等 App 激活后再装：构造函数里还没有 UIApplication / scene
    [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidBecomeActiveNotification
                                                      object:nil queue:NSOperationQueue.mainQueue
                                                  usingBlock:^(NSNotification *n) {
        install_ui();
        start_timer();
    }];
}
