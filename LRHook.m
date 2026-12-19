// LRHook — Lordrush (com.s01.global) 1.11.6 运行时数值面板
// Unity 2022.3 IL2CPP + Entitas ECS
// 通过 il2cpp 反射 API 操纵场上单位实体

#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <mach-o/dyld.h>
#import <dlfcn.h>

typedef void *(*fn_ptr)();

// ============ il2cpp 导出符号（UnityFramework 内） ============
static void *gUMod = NULL;
#define IL(name) dlopen_sym(name)
static void *dlopen_sym(const char *name) {
    static void *h = NULL;
    if (!h) {
        // 用 @executable_path 展开，不能写绝对路径 /Frameworks/...
        Dl_info info;
        if (dladdr((void *)&dlopen_sym, &info) && info.dli_fname) {
            char path[1024];
            NSString *self = [NSString stringWithUTF8String:info.dli_fname];
            NSString *dir = [self stringByDeletingLastPathComponent];   // .../Frameworks
            snprintf(path, sizeof(path), "%s/UnityFramework.framework/UnityFramework",
                     [dir UTF8String]);
            h = dlopen(path, RTLD_LAZY);
        }
        if (!h) h = dlopen("@executable_path/Frameworks/UnityFramework.framework/UnityFramework", RTLD_LAZY);
        if (!h) h = dlopen("UnityFramework", RTLD_LAZY);
        // 最后兜底：模块已加载时直接取主程序句柄
        if (!h) h = dlopen(NULL, RTLD_LAZY);
    }
    if (!h) return NULL;
    return dlsym(h, name);
}

// ============ il2cpp API ============
typedef void *(*il2cpp_domain_get_t)();
typedef void *(*il2cpp_domain_get_assemblies_t)(void *, size_t *);
typedef void *(*il2cpp_assembly_get_image_t)(void *);
typedef uint32_t (*il2cpp_image_get_class_count_t)(void *);
typedef void *(*il2cpp_image_get_class_t)(void *, uint32_t);
typedef const char *(*il2cpp_class_get_name_t)(void *);
typedef const char *(*il2cpp_class_get_namespace_t)(void *);
typedef void *(*il2cpp_thread_attach_t)(void *);
typedef void *(*il2cpp_class_get_method_from_name_t)(void *, const char *, int);
typedef void *(*il2cpp_runtime_invoke_t)(void *, void *, void **, void **);
typedef void *(*il2cpp_class_get_field_from_name_t)(void *, const char *);
typedef void (*il2cpp_field_get_value_t)(void *, void *, void *);
typedef void (*il2cpp_field_set_value_t)(void *, void *, void *);
typedef size_t (*il2cpp_field_get_offset_t)(void *);
typedef void *(*il2cpp_object_new_t)(void *);
typedef void *(*il2cpp_class_get_type_t)(void *);
typedef void *(*il2cpp_class_get_parent_t)(void *);
typedef void *(*il2cpp_class_get_fields_t)(void *, void **);
typedef const char *(*il2cpp_field_get_name_t)(void *);
typedef void *(*il2cpp_field_get_type_t)(void *);
typedef char *(*il2cpp_type_get_name_t)(void *);

static il2cpp_domain_get_t F_domain_get;
static il2cpp_domain_get_assemblies_t F_domain_get_assemblies;
static il2cpp_assembly_get_image_t F_assembly_get_image;
static il2cpp_image_get_class_count_t F_image_get_class_count;
static il2cpp_image_get_class_t F_image_get_class;
static il2cpp_class_get_name_t F_class_get_name;
static il2cpp_class_get_namespace_t F_class_get_namespace;
static il2cpp_thread_attach_t F_thread_attach;
static il2cpp_class_get_method_from_name_t F_class_get_method_from_name;
static il2cpp_runtime_invoke_t F_runtime_invoke;
static il2cpp_class_get_field_from_name_t F_class_get_field_from_name;
static il2cpp_field_get_value_t F_field_get_value;
static il2cpp_field_set_value_t F_field_set_value;
static il2cpp_field_get_offset_t F_field_get_offset;
static il2cpp_object_new_t F_object_new;
static il2cpp_class_get_type_t F_class_get_type;
static il2cpp_class_get_parent_t F_class_get_parent;
static il2cpp_class_get_fields_t F_class_get_fields;
static il2cpp_field_get_name_t F_field_get_name;

static int gReady = 0;

static void loadIl2cpp(void) {
    if (gReady) return;
    void *m = dlopen_sym("il2cpp_domain_get");
    if (!m) return;
    F_domain_get = (il2cpp_domain_get_t)m;
    F_domain_get_assemblies = (il2cpp_domain_get_assemblies_t)dlopen_sym("il2cpp_domain_get_assemblies");
    F_assembly_get_image = (il2cpp_assembly_get_image_t)dlopen_sym("il2cpp_assembly_get_image");
    F_image_get_class_count = (il2cpp_image_get_class_count_t)dlopen_sym("il2cpp_image_get_class_count");
    F_image_get_class = (il2cpp_image_get_class_t)dlopen_sym("il2cpp_image_get_class");
    F_class_get_name = (il2cpp_class_get_name_t)dlopen_sym("il2cpp_class_get_name");
    F_class_get_namespace = (il2cpp_class_get_namespace_t)dlopen_sym("il2cpp_class_get_namespace");
    F_thread_attach = (il2cpp_thread_attach_t)dlopen_sym("il2cpp_thread_attach");
    F_class_get_method_from_name = (il2cpp_class_get_method_from_name_t)dlopen_sym("il2cpp_class_get_method_from_name");
    F_runtime_invoke = (il2cpp_runtime_invoke_t)dlopen_sym("il2cpp_runtime_invoke");
    F_class_get_field_from_name = (il2cpp_class_get_field_from_name_t)dlopen_sym("il2cpp_class_get_field_from_name");
    F_field_get_value = (il2cpp_field_get_value_t)dlopen_sym("il2cpp_field_get_value");
    F_field_set_value = (il2cpp_field_set_value_t)dlopen_sym("il2cpp_field_set_value");
    F_field_get_offset = (il2cpp_field_get_offset_t)dlopen_sym("il2cpp_field_get_offset");
    F_object_new = (il2cpp_object_new_t)dlopen_sym("il2cpp_object_new");
    F_class_get_type = (il2cpp_class_get_type_t)dlopen_sym("il2cpp_class_get_type");
    F_class_get_parent = (il2cpp_class_get_parent_t)dlopen_sym("il2cpp_class_get_parent");
    F_class_get_fields = (il2cpp_class_get_fields_t)dlopen_sym("il2cpp_class_get_fields");
    F_field_get_name = (il2cpp_field_get_name_t)dlopen_sym("il2cpp_field_get_name");
    if (F_domain_get_assemblies && F_image_get_class) gReady = 1;
}

static void *findClass(const char *wantNs, const char *wantName) {
    if (!gReady) return NULL;
    void *dom = F_domain_get();
    if (!dom) return NULL;
    F_thread_attach(dom);
    size_t n = 0;
    void **asms = (void **)F_domain_get_assemblies(dom, &n);
    for (size_t i = 0; i < n; i++) {
        void *img = F_assembly_get_image(asms[i]);
        if (!img) continue;
        uint32_t cc = F_image_get_class_count(img);
        for (uint32_t k = 0; k < cc; k++) {
            void *c = F_image_get_class(img, k);
            if (!c) continue;
            const char *nm = F_class_get_name(c);
            if (!nm || strcmp(nm, wantName) != 0) continue;
            const char *ns = F_class_get_namespace(c);
            if (wantNs && wantNs[0]) {
                if (!ns || strcmp(ns, wantNs) != 0) continue;
            }
            return c;
        }
    }
    return NULL;
}

// 通过 il2cpp 字段偏移读/写
static int32_t fieldI32(void *obj, void *klass, const char *name, int *ok) {
    if (ok) *ok = 0;
    if (!gReady || !obj || !klass) return 0;
    void *f = F_class_get_field_from_name(klass, name);
    if (!f) return 0;
    size_t off = F_field_get_offset(f);
    int32_t v = *(int32_t *)((char *)obj + off);
    if (ok) *ok = 1;
    return v;
}

static void setFieldI32(void *obj, void *klass, const char *name, int32_t val) {
    if (!gReady || !obj || !klass) return;
    void *f = F_class_get_field_from_name(klass, name);
    if (!f) return;
    size_t off = F_field_get_offset(f);
    *(int32_t *)((char *)obj + off) = val;
}// ============ 战斗实体操作 ============
static void *gHPClass = NULL, *gATKClass = NULL;

static void initClasses(void) {
    loadIl2cpp();
    if (!gReady) return;
    gHPClass = findClass("CenturyGame.TowerDefense", "HP");
    gATKClass = findClass("CenturyGame.TowerDefense", "ATK");
}

// 遍历 UnityEngine.Object.FindObjectsOfType 找所有活着的目标
// 返回数量，指针写入 out（最多 max 个）
static int findAllOfClass(void *klass, void **out, int max) {
    if (!gReady || !klass) return 0;
    void *coreModule = NULL;
    // UnityEngine.CoreModule 里的 Object
    void *objClass = findClass("UnityEngine", "Object");
    if (!objClass) return 0;
    void *mtd = F_class_get_method_from_name(objClass, "FindObjectsOfType", 1);
    if (!mtd) return 0;
    void *type = F_class_get_type(klass);
    void *args[1] = { type };
    void *exc = NULL;
    void *arr = F_runtime_invoke(mtd, NULL, args, &exc);
    if (!arr) return 0;
    // Il2CppArray: +0x18 = length(实际是 max_length 在 +0x18), 元素从 +0x20
    void *data = (char *)arr + 0x20;
    int len = *(int *)((char *)arr + 0x18);
    int n = len < max ? len : max;
    for (int i = 0; i < n; i++) {
        out[i] = *(void **)((char *)data + i * 8);
    }
    return n;
}

// 修改场上所有单位的 HP 最大值（让血条极长）
static int boostHP(int32_t hpVal) {
    if (!gHPClass) return 0;
    void *units[512];
    int n = findAllOfClass(gHPClass, units, 512);
    int ok = 0;
    for (int i = 0; i < n; i++) {
        if (!units[i]) continue;
        setFieldI32(units[i], gHPClass, "maxHp", hpVal);
        setFieldI32(units[i], gHPClass, "oriMaxHp", hpVal);
        setFieldI32(units[i], gHPClass, "value", hpVal);
        ok++;
    }
    return ok;
}

// 修改场上所有单位的攻击力
static int boostATK(int32_t atkVal) {
    if (!gATKClass) return 0;
    void *units[512];
    int n = findAllOfClass(gATKClass, units, 512);
    int ok = 0;
    for (int i = 0; i < n; i++) {
        if (!units[i]) continue;
        setFieldI32(units[i], gATKClass, "value", atkVal);
        setFieldI32(units[i], gATKClass, "oriValue", atkVal);
        ok++;
    }
    return ok;
}

// 战斗速度
static void setBattleSpeed(float spd) {
    void *klass = findClass("CenturyGame.TowerDefense", "BattleTimeScale");
    if (!klass) return;
    void *units[64];
    int n = findAllOfClass(klass, units, 64);
    for (int i = 0; i < n; i++) {
        if (!units[i]) continue;
        void *f = F_class_get_field_from_name(klass, "value");
        if (f) {
            size_t off = F_field_get_offset(f);
            *(float *)((char *)units[i] + off) = spd;
        }
    }
}// ============ UI ============
@interface LRWindow : UIWindow
@property (nonatomic, strong) UIView *view;
@end
@implementation LRWindow
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    // 只让控件区域接收触摸，其余穿透给游戏
    for (UIView *v in self.subviews) {
        if (v.isUserInteractionEnabled && CGRectContainsPoint(v.frame, point)) return YES;
    }
    return NO;
}
@end

static LRWindow *gWin = nil;
static UILabel *gStat = nil;
static CGFloat gBallY = 0;

static void updateStat(void) {
    if (!gStat) return;
    int ok1 = 0, ok2 = 0;
    void *units[256];
    int nh = gHPClass ? findAllOfClass(gHPClass, units, 256) : 0;
    int na = gATKClass ? findAllOfClass(gATKClass, units, 256) : 0;
    gStat.text = [NSString stringWithFormat:@"单位 %d  攻 %d", nh, na];
}

static void applyAll(void) {
    initClasses();
    int nh = boostHP(100000000);
    int na = boostATK(100000);
    setBattleSpeed(2.0f);
    NSLog(@"[LRHook] HP单位=%d ATK单位=%d", nh, na);
    updateStat();
}

@interface LRPane : UIView
@end
@implementation LRPane
- (instancetype)initWithFrame:(CGRect)f {
    self = [super initWithFrame:f];
    if (!self) return nil;
    self.backgroundColor = [UIColor colorWithWhite:0.08 alpha:0.92];
    self.layer.cornerRadius = 14;
    self.layer.borderWidth = 1;
    self.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.15].CGColor;
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;

    CGFloat y = 14, w = f.size.width - 28;
    UILabel *t = [[UILabel alloc] initWithFrame:CGRectMake(14, y, w, 24)];
    t.text = @"Lordrush 面板";
    t.textColor = [UIColor whiteColor];
    t.font = [UIFont boldSystemFontOfSize:16];
    [self addSubview:t];
    y += 30;

    gStat = [[UILabel alloc] initWithFrame:CGRectMake(14, y, w, 18)];
    gStat.text = @"单位 0  攻 0";
    gStat.textColor = [UIColor colorWithWhite:0.7 alpha:1];
    gStat.font = [UIFont systemFontOfSize:11];
    [self addSubview:gStat];
    y += 26;

    NSArray *titles = @[@"无敌+秒杀", @"刷新单位"];
    for (NSString *ti in titles) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        b.frame = CGRectMake(14, y, w, 40);
        [b setTitle:ti forState:UIControlStateNormal];
        b.backgroundColor = [UIColor colorWithWhite:1 alpha:0.1];
        b.layer.cornerRadius = 9;
        [b setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        b.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
        if ([ti isEqualToString:@"无敌+秒杀"]) [b addTarget:self action:@selector(onApply) forControlEvents:UIControlEventTouchUpInside];
        else [b addTarget:self action:@selector(onRefresh) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:b];
        y += 46;
    }

    // 拖拽
    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(onPan:)];
    [self addGestureRecognizer:pan];
    return self;
}
- (void)onApply { applyAll(); }
- (void)onRefresh { updateStat(); }
- (void)onPan:(UIPanGestureRecognizer *)g {
    CGPoint p = [g translationInView:self.superview];
    self.center = CGPointMake(self.center.x + p.x, self.center.y + p.y);
    [g setTranslation:CGPointZero inView:self.superview];
}
@end

// 悬浮球
@interface LRBall : UIView
@end
@implementation LRBall
- (instancetype)initWithFrame:(CGRect)f {
    self = [super initWithFrame:f];
    self.backgroundColor = [UIColor colorWithRed:0.2 green:0.6 blue:1 alpha:0.9];
    self.layer.cornerRadius = f.size.width / 2;
    self.layer.borderWidth = 1.5;
    self.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.5].CGColor;
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    UILabel *l = [[UILabel alloc] initWithFrame:self.bounds];
    l.text = @"LR";
    l.textAlignment = NSTextAlignmentCenter;
    l.textColor = [UIColor whiteColor];
    l.font = [UIFont boldSystemFontOfSize:14];
    l.userInteractionEnabled = NO;
    [self addSubview:l];
    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(onPan:)];
    [self addGestureRecognizer:pan];
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(onTap)];
    [self addGestureRecognizer:tap];
    return self;
}
- (void)onPan:(UIPanGestureRecognizer *)g {
    CGPoint p = [g translationInView:self.superview];
    self.center = CGPointMake(self.center.x + p.x, self.center.y + p.y);
    [g setTranslation:CGPointZero inView:self.superview];
    gBallY = self.center.y;
}
- (void)onTap {
    if (!gWin) return;
    UIView *pane = gWin.view.subviews.count ? gWin.view.subviews[0] : nil;
    if (!pane) return;
    BOOL hidden = pane.alpha < 0.5;
    [UIView animateWithDuration:0.2 animations:^{ pane.alpha = hidden ? 1 : 0; }];
}
@end

static void buildUI(void) {
    if (gWin) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIWindowScene *scene = nil;
        for (UIScene *s in UIApplication.sharedApplication.connectedScenes) {
            if ([s isKindOfClass:[UIWindowScene class]]) { scene = (UIWindowScene *)s; break; }
        }
        CGRect sb = [UIScreen mainScreen].bounds;
        gWin = [[LRWindow alloc] initWithWindowScene:scene];
        gWin.frame = sb;
        gWin.windowLevel = UIWindowLevelAlert + 100;
        gWin.backgroundColor = [UIColor clearColor];
        gWin.rootViewController = [[UIViewController alloc] init];

        CGFloat pw = 220, ph = 210;
        LRPane *pane = [[LRPane alloc] initWithFrame:CGRectMake(sb.size.width - pw - 12, 60, pw, ph)];
        [gWin.rootViewController.view addSubview:pane];

        LRBall *ball = [[LRBall alloc] initWithFrame:CGRectMake(12, sb.size.height - 120, 44, 44)];
        [gWin.rootViewController.view addSubview:ball];

        gWin.hidden = NO;
        NSLog(@"[LRHook] UI ready");
    });
}// ============ 入口 ============
static void tryInit(void) {
    if (gReady) return;
    initClasses();
    if (gReady) {
        NSLog(@"[LRHook] il2cpp ready");
        buildUI();
    }
}

__attribute__((constructor))
static void LRHookInit(void) {
    // 探针：确认 dylib 是否被真正加载（写进 App 沙盒）
    {
        NSString *doc = [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES) firstObject];
        NSString *f = [doc stringByAppendingPathComponent:@"lrhook_loaded.txt"];
        [[NSString stringWithFormat:@"loaded at %@\nuid=%d\n", [NSDate date], getuid()]
            writeToFile:f atomically:YES encoding:NSUTF8StringEncoding error:nil];
    }
    NSLog(@"[LRHook] loaded");
    // Unity 加载需要时间，轮询等待
    dispatch_async(dispatch_get_global_queue(0, 0), ^{
        for (int i = 0; i < 600; i++) {   // 最多 120 秒
            @autoreleasepool {
                tryInit();
                if (gReady) break;
            }
            usleep(200 * 1000);
        }
        if (!gReady) NSLog(@"[LRHook] il2cpp not ready after 120s");
    });
}