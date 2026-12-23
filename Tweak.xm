// =====================================================================
//  XAI Dep — Device fingerprint spoof + jailbreak-detection bypass
//  iOS 15 ~ 18 · 18arm64 / arm64e · rootless / roothide
//
//  Lớp giả: obcull
//    UIDevice / hNSProcessInfo / NSFileManager / UIApplication(canOpenURL)
//    sysctl + sysctlbyname + uname
//    MobileGestalt (MGCopyAnswer / MGGetStringAnswer / MGGetBoolAnswer ...)
//    access / stat / lstat / stat64 / lstat64 / fopen / open / opendir
//    fork / system / popen / getenv / connect(frida) / pthread_getname_np
//    _dyld_get_image_name / dladdr plif kkng 699679
// to hiomn hdidk jsjjd
// gi  Config: /var/mobile/Library/Preferences/com.xoainfo.tweak.plist
//    Defaults = { ... }                 -> mặc định cho mọi app
//    Apps = { "bundle.id" = { ... } }   -> ghi đè theo từng app
// =====================================================================

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <substrate.h>

#import <CommonCrypto/CommonDigest.h>
#import <dlfcn.h>
#import <stdio.h>
#import <string.h>
#import <strings.h>
#import <errno.h>
#import <stdarg.h>
#import <stdint.h>
#import <stdlib.h>
#import <unistd.h>
#import <dirent.h>
#import <fcntl.h>
#import <pthread.h>
#import <sys/sysctl.h>
#import <sys/utsname.h>
#import <sys/stat.h>
#import <sys/socket.h>
#import <netinet/in.h>
#import <arpa/inet.h>
#import <mach-o/dyld.h>
#import <math.h>

/* =====================================================================
   1. CONFIG
   ===================================================================== */

static BOOL gXAIConfigLoading = NO;

static NSDictionary *XAIConfig(void) {
    static NSDictionary *config;
    static dispatch_once_t onceToken;
    if (gXAIConfigLoading) return @{};
    dispatch_once(&onceToken, ^{
        gXAIConfigLoading = YES;
        @autoreleasepool {
            NSDictionary *all = [NSDictionary dictionaryWithContentsOfFile:
                @"/var/mobile/Library/Preferences/com.xoainfo.tweak.plist"];
            NSDictionary *defaults = [all[@"Defaults"] isKindOfClass:NSDictionary.class] ? all[@"Defaults"] : nil;
            NSDictionary *apps = [all[@"Apps"] isKindOfClass:NSDictionary.class] ? all[@"Apps"] : nil;
            NSString *bundle = NSBundle.mainBundle.bundleIdentifier ?: @"";
            NSDictionary *app = [apps[bundle] isKindOfClass:NSDictionary.class] ? apps[bundle] : nil;
            NSMutableDictionary *merged = [NSMutableDictionary dictionary];
            if (defaults) [merged addEntriesFromDictionary:defaults];
            if (app) [merged addEntriesFromDictionary:app];
            config = [merged copy];
        }
        gXAIConfigLoading = NO;
    });
    return config ?: @{};
}

static NSString *XAIStr(NSString *key, NSString *fallback) {
    id v = XAIConfig()[key];
    if ([v isKindOfClass:NSString.class] && [(NSString *)v length]) return (NSString *)v;
    return fallback;
}

static NSString *XAIStrAny(NSArray<NSString *> *keys, NSString *fallback) {
    for (NSString *key in keys) {
        id v = XAIConfig()[key];
        if ([v isKindOfClass:NSString.class] && [(NSString *)v length]) return (NSString *)v;
    }
    return fallback;
}

static int64_t XAINum(NSString *key, int64_t fallback) {
    id v = XAIConfig()[key];
    if ([v isKindOfClass:NSNumber.class]) return [(NSNumber *)v longLongValue];
    if ([v isKindOfClass:NSString.class]) return strtoll([(NSString *)v UTF8String], NULL, 0);
    return fallback;
}

/* =====================================================================
   1b. DEVICE POOL — random mã máy khớp với màn hình
   ===================================================================== */

typedef struct {
    const char *model;        /* ProductType = hw.machine (vd "iPhone16,2") */
    const char *regulatory;   /* RegulatoryModelNumber, NULL = giữ nguyên */
    const char *board;        /* HardwareModel, NULL = giữ nguyên */
    int32_t chip;             /* ChipID, 0 = giữ nguyên */
    int width;                /* điểm (portrait) */
    int height;
    int nativeWidth;          /* pixel */
    int nativeHeight;
    int scale;
    int cpuCount;
    uint64_t memory;          /* bytes */
} XAIDeviceSpec;

/* Bảng máy: điểm màn hình + pixel thật + số nhân + CPU + RAM đi kèm.
   Chỉ giả các field có dữ liệu chắc chắn; field để NULL/0 thì giữ giá trị gốc. */
static const XAIDeviceSpec kXAIDevicePool[] = {
    /* model        regulatory  board     chip     w    h    nw    nh   scale cpu  memory */
    { "iPhone10,1", "A1863",    NULL,     0,      375, 667,  750, 1334, 2,    6, 2ULL << 30 }, /* 8 */
    { "iPhone10,2", "A1864",    NULL,     0,      414, 736, 1080, 1920, 3,    6, 3ULL << 30 }, /* 8 Plus */
    { "iPhone10,3", "A1865",    NULL,     0,      375, 812, 1125, 2436, 3,    6, 3ULL << 30 }, /* X */
    { "iPhone11,2", "A1920",    NULL,     0,      375, 812, 1125, 2436, 3,    6, 4ULL << 30 }, /* XS */
    { "iPhone11,4", "A1921",    NULL,     0,      414, 896, 1242, 2688, 3,    6, 4ULL << 30 }, /* XS Max */
    { "iPhone11,8", "A1984",    NULL,     0,      414, 896,  828, 1792, 2,    6, 3ULL << 30 }, /* XR */
    { "iPhone12,1", "A2111",    NULL,     0,      414, 896,  828, 1792, 2,    6, 4ULL << 30 }, /* 11 */
    { "iPhone12,3", "A2160",    NULL,     0,      375, 812, 1125, 2436, 3,    6, 4ULL << 30 }, /* 11 Pro */
    { "iPhone12,5", "A2218",    NULL,     0,      414, 896, 1242, 2688, 3,    6, 4ULL << 30 }, /* 11 Pro Max */
    { "iPhone12,8", "A2275",    NULL,     0,      375, 667,  750, 1334, 2,    6, 3ULL << 30 }, /* SE 2 */
    { "iPhone13,1", "A2176",    NULL,     0,      375, 812, 1080, 2340, 3,    6, 4ULL << 30 }, /* 12 mini */
    { "iPhone13,2", "A2172",    NULL,     0,      390, 844, 1170, 2532, 3,    6, 4ULL << 30 }, /* 12 */
    { "iPhone13,3", "A2341",    NULL,     0,      390, 844, 1170, 2532, 3,    6, 6ULL << 30 }, /* 12 Pro */
    { "iPhone13,4", "A2342",    NULL,     0,      428, 926, 1284, 2778, 3,    6, 6ULL << 30 }, /* 12 Pro Max */
    { "iPhone14,2", "A2483",    "D63AP",  0,      390, 844, 1170, 2532, 3,    6, 6ULL << 30 }, /* 13 Pro */
    { "iPhone14,3", "A2484",    "D64AP",  0,      428, 926, 1284, 2778, 3,    6, 6ULL << 30 }, /* 13 Pro Max */
    { "iPhone14,4", "A2481",    NULL,     0,      375, 812, 1080, 2340, 3,    6, 4ULL << 30 }, /* 13 mini */
    { "iPhone14,5", "A2482",    "D16AP",  0,      390, 844, 1170, 2532, 3,    6, 4ULL << 30 }, /* 13 */
    { "iPhone14,6", "A2595",    NULL,     0,      375, 667,  750, 1334, 2,    6, 4ULL << 30 }, /* SE 3 */
    { "iPhone14,7", "A2649",    "D27AP",  0,      390, 844, 1170, 2532, 3,    6, 6ULL << 30 }, /* 14 */
    { "iPhone14,8", "A2632",    "D28AP",  0,      428, 926, 1284, 2778, 3,    6, 6ULL << 30 }, /* 14 Plus */
    { "iPhone15,2", "A2650",    "D73AP",  0,      393, 852, 1179, 2556, 3,    6, 6ULL << 30 }, /* 14 Pro */
    { "iPhone15,3", "A2651",    "D74AP",  0,      430, 932, 1290, 2796, 3,    6, 6ULL << 30 }, /* 14 Pro Max */
    { "iPhone15,4", "A2846",    "D37AP",  0,      393, 852, 1179, 2556, 3,    6, 6ULL << 30 }, /* 15 */
    { "iPhone15,5", "A2847",    "D38AP",  0,      430, 932, 1290, 2796, 3,    6, 6ULL << 30 }, /* 15 Plus */
    { "iPhone16,1", "A2848",    "D83AP",  0x8130, 393, 852, 1179, 2556, 3,    6, 8ULL << 30 }, /* 15 Pro */
    { "iPhone16,2", "A2849",    "D84AP",  0x8130, 430, 932, 1290, 2796, 3,    6, 8ULL << 30 }, /* 15 Pro Max */
    { "iPhone17,1", "A3083",    "D93AP",  0,      402, 874, 1206, 2622, 3,    6, 8ULL << 30 }, /* 16 Pro */
    { "iPhone17,2", "A3084",    "D94AP",  0,      440, 956, 1320, 2868, 3,    6, 8ULL << 30 }, /* 16 Pro Max */
    { "iPhone17,3", "A3081",    "D47AP",  0,      393, 852, 1179, 2556, 3,    6, 8ULL << 30 }, /* 16 */
    { "iPhone17,4", "A3082",    "D48AP",  0,      430, 932, 1290, 2796, 3,    6, 8ULL << 30 }, /* 16 Plus */
    { "iPhone17,5", NULL,       NULL,     0,      390, 844, 1170, 2532, 3,    6, 8ULL << 30 }, /* 16e */
};

static BOOL gXAIDeviceActive = NO;   /* đang giả theo thiết bị đã chọn */
static BOOL gXAISpoofScreen = NO;    /* có giả UIScreen không */
static XAIDeviceSpec gXAIDevice;
static char gXAIDynamicModel[64];

static BOOL XAIBoolValue(id v, BOOL fallback) {
    if ([v isKindOfClass:NSNumber.class]) return [(NSNumber *)v boolValue];
    if ([v isKindOfClass:NSString.class]) {
        NSString *s = [(NSString *)v lowercaseString];
        if ([s isEqualToString:@"1"] || [s isEqualToString:@"true"] ||
            [s isEqualToString:@"yes"] || [s isEqualToString:@"on"]) return YES;
        if ([s isEqualToString:@"0"] || [s isEqualToString:@"false"] ||
            [s isEqualToString:@"no"] || [s isEqualToString:@"off"]) return NO;
    }
    return fallback;
}

static NSString *XAIRealModelIdentifier(void) {
    char buf[128] = {0};
    size_t len = sizeof(buf);
    if (sysctlbyname("hw.machine", buf, &len, NULL, 0) == 0 && buf[0])
        return [NSString stringWithUTF8String:buf];
    return nil;
}

static NSUserDefaults *XAIStateStore(void) {
    static NSUserDefaults *store;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        store = [[NSUserDefaults alloc] initWithSuiteName:@"com.xoainfo.tweak.state"];
    });
    return store;
}

/* Gọi trong %ctor, TRƯỚC khi cài hook, để đọc màn hình + model thật. */
static void XAIPrepareDevice(void) {
    @autoreleasepool {
        NSDictionary *cfg = XAIConfig();
        if (!XAIBoolValue(cfg[@"RandomDevice"], YES)) return;

        /* --- màn hình thật --- */
        int rw = 0, rh = 0, rnw = 0, rnh = 0, rscale = 0;
        if (NSClassFromString(@"UIScreen")) {
            UIScreen *screen = [UIScreen mainScreen];
            if (screen) {
                CGRect b = screen.bounds;
                CGRect nb = screen.nativeBounds;
                rw = (int)lround(b.size.width);
                rh = (int)lround(b.size.height);
                rnw = (int)lround(nb.size.width);
                rnh = (int)lround(nb.size.height);
                rscale = (int)lround(screen.scale);
                if (rw > rh) { int t = rw; rw = rh; rh = t; }
                if (rnw > rnh) { int t = rnw; rnw = rnh; rnh = t; }
            }
        }

        /* --- giá trị thật để fallback --- */
        NSString *realModel = XAIRealModelIdentifier();
        int realCPU = 6;
        uint64_t realMem = 8ULL << 30;
        {
            int ncpu = 0; size_t s = sizeof(ncpu);
            if (sysctlbyname("hw.ncpu", &ncpu, &s, NULL, 0) == 0 && ncpu > 0) realCPU = ncpu;
        }
        {
            uint64_t m = 0; size_t s = sizeof(m);
            if (sysctlbyname("hw.memsize", &m, &s, NULL, 0) == 0 && m > 0) realMem = m;
        }

        NSString *mode = [cfg[@"RandomMode"] isKindOfClass:NSString.class]
            ? [(NSString *)cfg[@"RandomMode"] lowercaseString] : @"match";
        BOOL anyMode = [mode isEqualToString:@"any"] || [mode isEqualToString:@"all"];
        BOOL spoofCfg = XAIBoolValue(cfg[@"SpoofScreen"], anyMode);

        NSSet<NSString *> *allow = nil;
        if ([cfg[@"ModelPool"] isKindOfClass:NSArray.class] && [(NSArray *)cfg[@"ModelPool"] count])
            allow = [NSSet setWithArray:(NSArray *)cfg[@"ModelPool"]];

        int total = (int)(sizeof(kXAIDevicePool) / sizeof(kXAIDevicePool[0]));
        int cands[128];
        int n = 0;

        if (anyMode) {
            for (int i = 0; i < total; i++) {
                if (!allow || [allow containsObject:[NSString stringWithUTF8String:kXAIDevicePool[i].model]])
                    cands[n++] = i;
            }
            if (n == 0)
                for (int i = 0; i < total; i++) cands[n++] = i;
        } else if (rw > 0 && rnw > 0) {
            /* ưu tiên khớp cả điểm + pixel, rồi pixel, rồi điểm */
            for (int pass = 0; pass < 3 && n == 0; pass++) {
                for (int i = 0; i < total; i++) {
                    const XAIDeviceSpec *d = &kXAIDevicePool[i];
                    if (allow && ![allow containsObject:[NSString stringWithUTF8String:d->model]]) continue;
                    BOOL pt = (d->width == rw && d->height == rh);
                    BOOL px = (d->nativeWidth == rnw && d->nativeHeight == rnh);
                    BOOL ok = (pass == 0) ? (pt && px) : (pass == 1 ? px : pt);
                    if (ok) cands[n++] = i;
                }
            }
        }

        /* Nếu còn máy khác cùng màn hình thì tránh chọn đúng model thật */
        if (!anyMode && n > 1 && realModel.length) {
            int alt = 0;
            for (int k = 0; k < n; k++) {
                if (strcmp(kXAIDevicePool[cands[k]].model, realModel.UTF8String) != 0)
                    cands[alt++] = cands[k];
            }
            if (alt > 0) n = alt;
        }

        if (n == 0) {
            /* Không có máy nào trong bảng khớp màn hình -> giữ model thật */
            if (realModel.length) {
                memset(&gXAIDevice, 0, sizeof(gXAIDevice));
                strlcpy(gXAIDynamicModel, realModel.UTF8String, sizeof(gXAIDynamicModel));
                gXAIDevice.model = gXAIDynamicModel;
                gXAIDevice.width = rw;
                gXAIDevice.height = rh;
                gXAIDevice.nativeWidth = rnw;
                gXAIDevice.nativeHeight = rnh;
                gXAIDevice.scale = rscale > 0 ? rscale : 3;
                gXAIDevice.cpuCount = realCPU;
                gXAIDevice.memory = realMem;
                gXAIDeviceActive = YES;
                gXAISpoofScreen = NO;
            }
            return;
        }

        /* --- chọn + nhớ lại để không đổi mỗi lần mở app --- */
        BOOL persist = XAIBoolValue(cfg[@"RandomPersist"], YES);
        NSUserDefaults *store = XAIStateStore();
        NSString *token = nil;
        id rawToken = cfg[@"ReseedToken"];
        if ([rawToken isKindOfClass:NSString.class]) token = rawToken;
        else if ([rawToken isKindOfClass:NSNumber.class]) token = [rawToken stringValue];

        NSString *sig = [NSString stringWithFormat:@"%@|%d|%dx%d|%dx%d", mode, rscale, rw, rh, rnw, rnh];
        NSString *savedModel = persist ? [store stringForKey:@"Model"] : nil;
        NSString *savedSig = persist ? [store stringForKey:@"Signature"] : nil;
        NSString *savedToken = persist ? [store stringForKey:@"ReseedToken"] : nil;
        BOOL tokenChanged = token.length && !(savedToken && [savedToken isEqualToString:token]);

        int chosen = -1;
        if (savedModel.length && [savedSig isEqualToString:sig] && !tokenChanged) {
            for (int k = 0; k < n; k++) {
                if (strcmp(kXAIDevicePool[cands[k]].model, savedModel.UTF8String) == 0) {
                    chosen = cands[k];
                    break;
                }
            }
        }
        if (chosen < 0) chosen = cands[arc4random_uniform((uint32_t)n)];

        gXAIDevice = kXAIDevicePool[chosen];
        gXAIDeviceActive = YES;
        gXAISpoofScreen = spoofCfg && (gXAIDevice.width > 0);

        if (persist) {
            [store setObject:[NSString stringWithUTF8String:gXAIDevice.model] forKey:@"Model"];
            [store setObject:sig forKey:@"Signature"];
            if (token.length) [store setObject:token forKey:@"ReseedToken"];
            [store synchronize];
        }
    }
}

/* =====================================================================
   2. CACHED IDENTITY
   ===================================================================== */

static NSString *XAIDeviceModel(void) {
    static NSString *v;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        if (gXAIDeviceActive && gXAIDevice.model && gXAIDevice.model[0]) {
            v = [NSString stringWithUTF8String:gXAIDevice.model];
        } else {
            v = XAIStrAny(@[@"DeviceModel", @"Model"], @"iPhone16,2");
        }
    });
    return v;
}

static NSString *XAISystemVersion(void) {
    static NSString *v;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        v = XAIStr(@"SystemVersion", @"17.5.1");
    });
    return v;
}

static NSString *XAIBuildVersion(void) {
    static NSString *v;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        v = XAIStr(@"BuildVersion", @"21F90");
    });
    return v;
}

static NSString *XAISystemName(void) {
    static NSString *v;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        v = XAIStr(@"SystemName", @"iOS");
    });
    return v;
}

static NSString *XAIDeviceName(void) {
    static NSString *v;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        v = XAIStrAny(@[@"DeviceName", @"Name"], @"iPhone");
    });
    return v;
}

static NSString *XAIProductType(void) {
    static NSString *v;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        if (gXAIDeviceActive && gXAIDevice.model && gXAIDevice.model[0]) {
            v = [NSString stringWithUTF8String:gXAIDevice.model];
        } else {
            v = XAIStr(@"ProductType", XAIDeviceModel());
        }
    });
    return v;
}

static NSString *XAIKernelRelease(void) {
    static NSString *v;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSString *cfg = XAIStr(@"KernelRelease", nil);
        if (cfg.length) { v = cfg; return; }
        NSArray<NSString *> *p = [XAISystemVersion() componentsSeparatedByString:@"."];
        NSInteger major = p.count > 0 ? [p[0] integerValue] : 17;
        NSInteger minor = p.count > 1 ? [p[1] integerValue] : 0;
        /* iOS 16 -> Darwin 22, 17 -> 23, 18 -> 24 */
        v = [NSString stringWithFormat:@"%ld.%ld.0", (long)(major + 6), (long)minor];
    });
    return v;
}

static NSString *XAIGetOSVersionString(void) {
    static NSString *v;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSString *cfg = XAIStr(@"OSVersionString", nil);
        if (cfg.length) { v = cfg; return; }
        v = [NSString stringWithFormat:@"Version %@ (Build %@)", XAISystemVersion(), XAIBuildVersion()];
    });
    return v;
}

static uint64_t XAIMemorySize(void) {
    if (gXAIDeviceActive && gXAIDevice.memory > 0) return gXAIDevice.memory;
    return (uint64_t)XAINum(@"MemorySize", 8ULL * 1024ULL * 1024ULL * 1024ULL);
}

static int XAICPUCount(void) {
    if (gXAIDeviceActive && gXAIDevice.cpuCount > 0) return gXAIDevice.cpuCount;
    return (int)XAINum(@"CPUCount", 6);
}

static const char *XAIModelC(void) {
    static const char *v;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ v = strdup(XAIDeviceModel().UTF8String); });
    return v ?: "iPhone16,2";
}
static const char *XAISystemVersionC(void) {
    static const char *v;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ v = strdup(XAISystemVersion().UTF8String); });
    return v ?: "17.5.1";
}
static const char *XAIBuildVersionC(void) {
    static const char *v;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ v = strdup(XAIBuildVersion().UTF8String); });
    return v ?: "21F90";
}
static const char *XAIKernelReleaseC(void) {
    static const char *v;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ v = strdup(XAIKernelRelease().UTF8String); });
    return v ?: "23.5.0";
}

static NSString *XAIVendorUUID(void) {
    static NSString *v;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSString *cfg = XAIStr(@"IdentifierForVendor", nil);
        if (cfg.length) { v = cfg; return; }
        NSString *seed = NSBundle.mainBundle.bundleIdentifier ?: @"com.apple.zaka";
        unsigned char d[CC_MD5_DIGEST_LENGTH];
        CC_MD5(seed.UTF8String, (CC_LONG)strlen(seed.UTF8String), d);
        d[6] = (d[6] & 0x0F) | 0x40;
        d[8] = (d[8] & 0x3F) | 0x80;
        v = [NSString stringWithFormat:
            @"%02X%02X%02X%02X-%02X%02X-%02X%02X-%02X%02X-%02X%02X%02X%02X%02X%02X",
            d[0], d[1], d[2], d[3], d[4], d[5], d[6], d[7],
            d[8], d[9], d[10], d[11], d[12], d[13], d[14], d[15]];
    });
    return v;
}

static NSOperatingSystemVersion XAIOperatingSystemVersion(void) {
    NSArray<NSString *> *p = [XAISystemVersion() componentsSeparatedByString:@"."];
    NSOperatingSystemVersion v = {0, 0, 0};
    v.majorVersion = p.count > 0 ? [p[0] integerValue] : 17;
    v.minorVersion = p.count > 1 ? [p[1] integerValue] : 0;
    v.patchVersion = p.count > 2 ? [p[2] integerValue] : 0;
    return v;
}

static BOOL XAIVersionAtLeast(NSOperatingSystemVersion a, NSOperatingSystemVersion b) {
    if (a.majorVersion != b.majorVersion) return a.majorVersion > b.majorVersion;
    if (a.minorVersion != b.minorVersion) return a.minorVersion > b.minorVersion;
    return a.patchVersion >= b.patchVersion;
}

/* =====================================================================
   3. JAILBREAK ARTIFACT PATHS
   ===================================================================== */

static const char * const kXAIDenyPrefixes[] = {
    "/Applications/Cydia.app",
    "/Applications/Sileo.app",
    "/Applications/Zebra.app",
    "/Applications/Installer.app",
    "/Applications/Filza.app",
    "/Applications/Unc0ver.app",
    "/Applications/Taurine.app",
    "/Applications/Dopamine.app",
    "/Applications/TrollStore.app",
    "/Applications/blackra1n.app",
    "/Applications/limera1n.app",
    "/Applications/greenpois0n.app",
    "/Applications/rocky-racoon.app",
    "/Applications/FakeCarrier.app",
    "/Applications/Icy.app",
    "/Applications/IntelliScreen.app",
    "/Applications/SBSettings.app",
    "/Applications/WinterBoard.app",
    "/usr/sbin/sshd",
    "/usr/bin/sshd",
    "/usr/sbin/frida-server",
    "/usr/bin/frida-server",
    "/usr/bin/cycript",
    "/usr/sbin/cycript",
    "/usr/bin/apt",
    "/usr/bin/apt-get",
    "/usr/bin/dpkg",
    "/bin/bash",
    "/etc/apt",
    "/etc/cydia",
    "/etc/ssh/sshd_config",
    "/var/lib/apt",
    "/var/lib/dpkg",
    "/var/cache/apt",
    "/var/mobile/Library/Cydia",
    "/var/mobile/Library/Sileo",
    "/var/mobile/Library/Preferences/com.saurik.Cydia.plist",
    "/var/mobile/Library/Preferences/com.opa334.dopamine.plist",
    "/var/mobile/Library/Preferences/com.sileo.app.plist",
    "/var/mobile/.cydia_no_stash",
    "/var/mobile/.installed_unc0ver",
    "/var/mobile/.jailbroken",
    "/var/mobile/.bootstrapped",
    "/var/mobile/.installed_taurine",
    "/var/tmp/cydia.log",
    "/Library/MobileSubstrate",
    "/usr/lib/libsubstrate.dylib",
    "/usr/lib/libsubstitute.dylib",
    "/usr/lib/substitute-inserter.dylib",
    "/usr/lib/substitute-loader.dylib",
    "/usr/lib/libhooker.dylib",
    "/usr/lib/libellekit.dylib",
    "/usr/lib/libfullelf.dylib",
    "/usr/lib/libcycript.dylib",
    "/usr/lib/TweakInject",
    "/Library/TweakInject",
    "/usr/libexec/cydia",
    "/usr/libexec/sileod",
    "/usr/libexec/substrate",
    "/usr/share/cydia",
    "/usr/libexec/ssh-keysign",
    "/usr/libexec/sftp-server",
    "/usr/libexec/sshd-keygen-wrapper",
    "/var/jb",
    "/var/jailbreak",
};

static BOOL XAIDenyMatch(const char *p) {
    for (size_t i = 0; i < sizeof(kXAIDenyPrefixes) / sizeof(kXAIDenyPrefixes[0]); i++) {
        const char *d = kXAIDenyPrefixes[i];
        size_t l = strlen(d);
        if (strncasecmp(p, d, l) == 0) {
            char c = p[l];
            if (c == '\0' || c == '/') return YES;
        }
    }
    return NO;
}

static BOOL XAIIsDeniedPath(const char *path) {
    if (!path || !*path) return NO;
    if (XAIDenyMatch(path)) return YES;
    if (strncmp(path, "/private/", 9) == 0) {
        if (XAIDenyMatch(path + 8)) return YES;  // bỏ "/private" -> "/var/..."
    }
    return NO;
}

static BOOL XAIIsDeniedNSStringPath(NSString *path) {
    if (![path isKindOfClass:NSString.class] || !path.length) return NO;
    return XAIIsDeniedPath(path.fileSystemRepresentation);
}

static BOOL XAIIsJailbreakImageName(const char *name) {
    if (!name || !*name) return NO;
    static const char * const keys[] = {
        "Substrate", "substrate", "Substitute", "substitute",
        "libhooker", "ellekit", "TweakInject", "Cydia", "Sileo",
        "frida", "Frida", "linjector", "FLEX", "Filza", "cycript",
        "Dopamine", "Taurine", "unc0ver", "TrollStore", "libfullelf",
        "/var/jb"
    };
    for (size_t i = 0; i < sizeof(keys) / sizeof(keys[0]); i++) {
        if (strstr(name, keys[i])) return YES;
    }
    return NO;
}

/* =====================================================================
   4. HOOK HELPERS
   ===================================================================== */

static void *(*orig_dlsym)(void *, const char *);
static void *(*orig_dlopen)(const char *, int);
static bool (*orig_dlopen_preflight)(const char *);

static void *XAILookupSymbol(void *handle, const char *sym) {
    if (orig_dlsym) return orig_dlsym(handle, sym);
    return dlsym(handle, sym);
}

static BOOL XAIHookSymbol(const char *lib, const char *sym, void *replacement, void **original) {
    void *addr = XAILookupSymbol(RTLD_DEFAULT, sym);
    if (!addr && lib) {
        void *handle = (orig_dlopen ? orig_dlopen(lib, RTLD_LAZY) : dlopen(lib, RTLD_LAZY));
        if (handle) addr = XAILookupSymbol(handle, sym);
    }
    if (!addr) return NO;
    MSHookFunction(addr, replacement, original);
    return YES;
}

static int XAICopyString(const char *s, void *oldp, size_t *oldlenp) {
    if (!s) return -1;
    size_t len = strlen(s) + 1;
    if (oldlenp) {
        if (oldp && *oldlenp < len) { *oldlenp = len; errno = ENOMEM; return -1; }
        *oldlenp = len;
    }
    if (oldp) memcpy(oldp, s, len);
    return 0;
}

static int XAICopyInt(int v, void *oldp, size_t *oldlenp) {
    size_t len = sizeof(int);
    if (oldlenp) {
        if (oldp && *oldlenp < len) { *oldlenp = len; errno = ENOMEM; return -1; }
        *oldlenp = len;
    }
    if (oldp) memcpy(oldp, &v, len);
    return 0;
}

static int XAICopyUInt64(uint64_t v, void *oldp, size_t *oldlenp) {
    size_t len = sizeof(uint64_t);
    if (oldlenp) {
        if (oldp && *oldlenp < len) { *oldlenp = len; errno = ENOMEM; return -1; }
        *oldlenp = len;
    }
    if (oldp) memcpy(oldp, &v, len);
    return 0;
}

/* =====================================================================
   5. sysctl / sysctlbyname / uname
   ===================================================================== */

static int (*orig_sysctlbyname)(const char *, void *, size_t *, void *, size_t);

static int xai_sysctlbyname(const char *name, void *oldp, size_t *oldlenp, void *newp, size_t newlen) {
    if (name && oldp) {
        if (!strcmp(name, "hw.machine") || !strcmp(name, "hw.model"))
            return XAICopyString(XAIModelC(), oldp, oldlenp);
        if (!strcmp(name, "hw.machine_arch"))
            return XAICopyString("arm64e", oldp, oldlenp);
        if (!strcmp(name, "hw.ncpu") || !strcmp(name, "hw.physicalcpu") ||
            !strcmp(name, "hw.logicalcpu") || !strcmp(name, "hw.physicalcpu_max") ||
            !strcmp(name, "hw.logicalcpu_max"))
            return XAICopyInt(XAICPUCount(), oldp, oldlenp);
        if (!strcmp(name, "hw.memsize"))
            return XAICopyUInt64(XAIMemorySize(), oldp, oldlenp);
        if (!strcmp(name, "kern.osproductversion"))
            return XAICopyString(XAISystemVersionC(), oldp, oldlenp);
        if (!strcmp(name, "kern.osversion"))
            return XAICopyString(XAIBuildVersionC(), oldp, oldlenp);
        if (!strcmp(name, "kern.osrelease"))
            return XAICopyString(XAIKernelReleaseC(), oldp, oldlenp);
        if (!strcmp(name, "kern.ostype"))
            return XAICopyString("Darwin", oldp, oldlenp);
    }
    return orig_sysctlbyname ? orig_sysctlbyname(name, oldp, oldlenp, newp, newlen) : -1;
}

static int (*orig_sysctl)(int *, u_int, void *, size_t *, void *, size_t);

static int xai_sysctl(int *name, u_int namelen, void *oldp, size_t *oldlenp, void *newp, size_t newlen) {
    if (name && namelen >= 2 && oldp) {
        if (name[0] == CTL_HW) {
            switch (name[1]) {
                case HW_MACHINE:
                case HW_MODEL:
                    return XAICopyString(XAIModelC(), oldp, oldlenp);
                case HW_MACHINE_ARCH:
                    return XAICopyString("arm64e", oldp, oldlenp);
                case HW_NCPU:
                    return XAICopyInt(XAICPUCount(), oldp, oldlenp);
                case HW_MEMSIZE:
                    return XAICopyUInt64(XAIMemorySize(), oldp, oldlenp);
                default:
                    break;
            }
        } else if (name[0] == CTL_KERN) {
            if (name[1] == KERN_OSVERSION)
                return XAICopyString(XAIBuildVersionC(), oldp, oldlenp);
            if (name[1] == KERN_OSRELEASE)
                return XAICopyString(XAIKernelReleaseC(), oldp, oldlenp);
            if (name[1] == KERN_OSTYPE)
                return XAICopyString("Darwin", oldp, oldlenp);
        }
    }
    return orig_sysctl ? orig_sysctl(name, namelen, oldp, oldlenp, newp, newlen) : -1;
}

static int (*orig_uname)(struct utsname *);

static int xai_uname(struct utsname *buf) {
    int r = orig_uname ? orig_uname(buf) : -1;
    if (r == 0 && buf) {
        strlcpy(buf->machine, XAIModelC(), sizeof(buf->machine));
        strlcpy(buf->release, XAIKernelReleaseC(), sizeof(buf->release));
        strlcpy(buf->nodename, "iPhone", sizeof(buf->nodename));
    }
    return r;
}

/* =====================================================================
   6. FILE SYSTEM
   ===================================================================== */

static int (*orig_access)(const char *, int);

static int xai_access(const char *path, int amode) {
    if (XAIIsDeniedPath(path)) { errno = ENOENT; return -1; }
    if ((amode & W_OK) && path) {
        if (!strcmp(path, "/") || !strcmp(path, "/private") ||
            !strcmp(path, "/private/etc") || !strcmp(path, "/var")) {
            errno = EACCES;
            return -1;
        }
    }
    return orig_access ? orig_access(path, amode) : -1;
}

static int (*orig_stat)(const char *, struct stat *);

static int xai_stat(const char *path, struct stat *buf) {
    if (XAIIsDeniedPath(path)) { errno = ENOENT; return -1; }
    return orig_stat ? orig_stat(path, buf) : -1;
}

static int (*orig_lstat)(const char *, struct stat *);

static int xai_lstat(const char *path, struct stat *buf) {
    if (XAIIsDeniedPath(path)) { errno = ENOENT; return -1; }
    return orig_lstat ? orig_lstat(path, buf) : -1;
}

static int (*orig_stat64)(const char *, void *);

static int xai_stat64(const char *path, void *buf) {
    if (XAIIsDeniedPath(path)) { errno = ENOENT; return -1; }
    return orig_stat64 ? orig_stat64(path, buf) : -1;
}

static int (*orig_lstat64)(const char *, void *);

static int xai_lstat64(const char *path, void *buf) {
    if (XAIIsDeniedPath(path)) { errno = ENOENT; return -1; }
    return orig_lstat64 ? orig_lstat64(path, buf) : -1;
}

static FILE *(*orig_fopen)(const char *, const char *);

static FILE *xai_fopen(const char *path, const char *mode) {
    if (XAIIsDeniedPath(path)) { errno = ENOENT; return NULL; }
    return orig_fopen ? orig_fopen(path, mode) : NULL;
}

static int (*orig_open)(const char *, int, ...);

static int xai_open(const char *path, int oflag, ...) {
    mode_t mode = 0;
    if (oflag & O_CREAT) {
        va_list ap;
        va_start(ap, oflag);
        mode = va_arg(ap, int);
        va_end(ap);
    }
    if (XAIIsDeniedPath(path)) { errno = ENOENT; return -1; }
    if (!orig_open) return -1;
    if (oflag & O_CREAT) return orig_open(path, oflag, mode);
    return orig_open(path, oflag);
}

static DIR *(*orig_opendir)(const char *);

static DIR *xai_opendir(const char *path) {
    if (XAIIsDeniedPath(path)) { errno = ENOENT; return NULL; }
    return orig_opendir ? orig_opendir(path) : NULL;
}

/* =====================================================================
   7. PROCESS / ENV / FRIDA
   ===================================================================== */

static pid_t (*orig_fork)(void);

static pid_t xai_fork(void) {
    errno = EPERM;
    return -1;
}

static int (*orig_system)(const char *);

static int xai_system(const char *cmd) {
    errno = EPERM;
    return -1;
}

static FILE *(*orig_popen)(const char *, const char *);

static FILE *xai_popen(const char *cmd, const char *type) {
    errno = EPERM;
    return NULL;
}

static char *(*orig_getenv)(const char *);

static char *xai_getenv(const char *name) {
    if (name && (!strcmp(name, "DYLD_INSERT_LIBRARIES") ||
                 !strcmp(name, "DYLD_LIBRARY_PATH") ||
                 !strcmp(name, "DYLD_FRAMEWORK_PATH")))
        return NULL;
    return orig_getenv ? orig_getenv(name) : NULL;
}

static int (*orig_connect)(int, const struct sockaddr *, socklen_t);

static int xai_connect(int sockfd, const struct sockaddr *addr, socklen_t addrlen) {
    if (addr && addr->sa_family == AF_INET) {
        const struct sockaddr_in *sin = (const struct sockaddr_in *)addr;
        uint16_t port = ntohs(sin->sin_port);
        if (sin->sin_addr.s_addr == htonl(INADDR_LOOPBACK) && port >= 27040 && port <= 27050) {
            errno = ECONNREFUSED;
            return -1;
        }
    } else if (addr && addr->sa_family == AF_INET6) {
        const struct sockaddr_in6 *sin6 = (const struct sockaddr_in6 *)addr;
        uint16_t port = ntohs(sin6->sin6_port);
        if (IN6_IS_ADDR_LOOPBACK(&sin6->sin6_addr) && port >= 27040 && port <= 27050) {
            errno = ECONNREFUSED;
            return -1;
        }
    }
    return orig_connect ? orig_connect(sockfd, addr, addrlen) : -1;
}

static int (*orig_pthread_getname_np)(pthread_t, char *, size_t);

static int xai_pthread_getname_np(pthread_t thread, char *name, size_t len) {
    int r = orig_pthread_getname_np ? orig_pthread_getname_np(thread, name, len) : -1;
    if (r == 0 && name && (strstr(name, "frida") || strstr(name, "Frida") ||
        strstr(name, "gum-js") || strstr(name, "gmain") || strstr(name, "linjector"))) {
        snprintf(name, len, "com.apple.root.default-qos");
    }
    return r;
}

static const char *(*orig_dyld_get_image_name)(uint32_t);
static const struct mach_header *(*orig_dyld_get_image_header)(uint32_t);
static intptr_t (*orig_dyld_get_image_vmaddr_slide)(uint32_t);
static uint32_t (*orig_dyld_image_count)(void);

#define XAI_MAX_IMAGES 4096
static uint32_t gXAIImageMap[XAI_MAX_IMAGES];
static uint32_t gXAIFilteredCount = 0;
static dispatch_once_t gXAIImageMapOnce;

static void XAIBuildImageMap(void) {
    dispatch_once(&gXAIImageMapOnce, ^{
        uint32_t total = orig_dyld_image_count ? orig_dyld_image_count() : 0;
        if (total > XAI_MAX_IMAGES) total = XAI_MAX_IMAGES;
        uint32_t out = 0;
        for (uint32_t i = 0; i < total; i++) {
            const char *n = orig_dyld_get_image_name ? orig_dyld_get_image_name(i) : NULL;
            if (n && XAIIsJailbreakImageName(n)) continue;
            gXAIImageMap[out++] = i;
        }
        gXAIFilteredCount = out;
    });
}

static uint32_t xai_dyld_image_count(void) {
    XAIBuildImageMap();
    return gXAIFilteredCount;
}

static const char *xai_dyld_get_image_name(uint32_t index) {
    XAIBuildImageMap();
    if (index < gXAIFilteredCount) {
        uint32_t raw = gXAIImageMap[index];
        return orig_dyld_get_image_name ? orig_dyld_get_image_name(raw) : NULL;
    }
    const char *name = orig_dyld_get_image_name ? orig_dyld_get_image_name(index) : NULL;
    if (name && XAIIsJailbreakImageName(name)) return "/usr/lib/system/libsystem_kernel.dylib";
    return name;
}

static const struct mach_header *xai_dyld_get_image_header(uint32_t index) {
    XAIBuildImageMap();
    if (index < gXAIFilteredCount && orig_dyld_get_image_header) {
        return orig_dyld_get_image_header(gXAIImageMap[index]);
    }
    return orig_dyld_get_image_header ? orig_dyld_get_image_header(index) : NULL;
}

static intptr_t xai_dyld_get_image_vmaddr_slide(uint32_t index) {
    XAIBuildImageMap();
    if (index < gXAIFilteredCount && orig_dyld_get_image_vmaddr_slide) {
        return orig_dyld_get_image_vmaddr_slide(gXAIImageMap[index]);
    }
    return orig_dyld_get_image_vmaddr_slide ? orig_dyld_get_image_vmaddr_slide(index) : 0;
}

static int (*orig_dladdr)(const void *, Dl_info *);

static int xai_dladdr(const void *addr, Dl_info *info) {
    int r = orig_dladdr ? orig_dladdr(addr, info) : 0;
    if (r && info && info->dli_fname && XAIIsJailbreakImageName(info->dli_fname)) {
        info->dli_fname = "/usr/lib/system/libsystem_kernel.dylib";
    }
    return r;
}

/* dlsym: ẩn các symbol hooking / frida */
static void *xai_dlsym(void *handle, const char *symbol) {
    if (symbol) {
        if (!strcmp(symbol, "MSHookFunction") || !strcmp(symbol, "MSHookMessageEx") ||
            !strcmp(symbol, "MSFindSymbol") || !strcmp(symbol, "MSGetImageByName") ||
            !strcmp(symbol, "MSHookIvar") || !strcmp(symbol, "SubstrateHookFunction") ||
            strstr(symbol, "frida") || strstr(symbol, "Frida")) {
            return NULL;
        }
    }
    return orig_dlsym ? orig_dlsym(handle, symbol) : NULL;
}

/* dlopen / dlopen_preflight: chặn nạp thư viện jailbreak */
static void *xai_dlopen(const char *path, int mode) {
    if (path && (XAIIsDeniedPath(path) || XAIIsJailbreakImageName(path))) {
        errno = ENOENT;
        return NULL;
    }
    return orig_dlopen ? orig_dlopen(path, mode) : NULL;
}

static bool xai_dlopen_preflight(const char *path) {
    if (path && (XAIIsDeniedPath(path) || XAIIsJailbreakImageName(path))) return false;
    return orig_dlopen_preflight ? orig_dlopen_preflight(path) : false;
}

/* =====================================================================
   8. MobileGestalt
   ===================================================================== */

static NSDictionary *XAIGestaltMap(void) {
    static NSDictionary *map;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSMutableDictionary *m = [NSMutableDictionary dictionary];
        m[@"ProductType"] = XAIProductType();
        m[@"ProductVersion"] = XAISystemVersion();
        m[@"BuildVersion"] = XAIBuildVersion();
        m[@"ProductName"] = @"iPhone OS";
        m[@"DeviceClass"] = @"iPhone";
        m[@"UniqueDeviceID"] = XAIStr(@"UniqueDeviceID", @"00008130-001A2B3C4D5E6F70");
        m[@"SerialNumber"] = XAIStr(@"SerialNumber", @"F2LX9ABCDEFG");
        m[@"MLBSerialNumber"] = XAIStr(@"MLBSerialNumber", @"F2LX1234ABCD56789");
        m[@"WiFiAddress"] = XAIStr(@"WiFiAddress", @"a4:83:e7:1b:2c:3e");
        m[@"BluetoothAddress"] = XAIStr(@"BluetoothAddress", @"a4:83:e7:1b:2c:3d");
        m[@"InternationalMobileEquipmentIdentity"] = XAIStr(@"IMEI", @"356789012345678");
        m[@"MobileEquipmentIdentifier"] = XAIStr(@"MEID", @"35456789012345");
        m[@"UserAssignedDeviceName"] = XAIDeviceName();
        if (gXAIDeviceActive) {
            /* đang random: chỉ ghi các field có dữ liệu khớp máy đã chọn */
            if (gXAIDevice.regulatory) m[@"RegulatoryModelNumber"] = [NSString stringWithUTF8String:gXAIDevice.regulatory];
        } else {
            m[@"RegulatoryModelNumber"] = XAIStr(@"RegulatoryModelNumber", @"A2849");
            m[@"ChipID"] = @(0x8130);
        }
        NSDictionary *extra = XAIConfig()[@"Gestalt"];
        if ([extra isKindOfClass:NSDictionary.class]) {
            for (NSString *k in extra) {
                if (gXAIDeviceActive && ([k isEqualToString:@"HardwareModel"] ||
                                         [k isEqualToString:@"ChipID"] ||
                                         [k isEqualToString:@"RegulatoryModelNumber"])) continue;
                m[k] = extra[k];
            }
        }
        if (gXAIDeviceActive) {
            if (gXAIDevice.board) m[@"HardwareModel"] = [NSString stringWithUTF8String:gXAIDevice.board];
            if (gXAIDevice.chip != 0) m[@"ChipID"] = @(gXAIDevice.chip);
        }
        map = [m copy];
    });
    return map;
}

typedef CFTypeRef (*MGCopyAnswer_t)(CFStringRef);
static MGCopyAnswer_t orig_MGCopyAnswer;

static CFTypeRef xai_MGCopyAnswer(CFStringRef key) {
    if (key) {
        id v = XAIGestaltMap()[(__bridge NSString *)key];
        if (v) return CFRetain((__bridge CFTypeRef)v);
    }
    return orig_MGCopyAnswer ? orig_MGCopyAnswer(key) : NULL;
}

typedef CFStringRef (*MGGetStringAnswer_t)(CFStringRef);
static MGGetStringAnswer_t orig_MGGetStringAnswer;

static CFStringRef xai_MGGetStringAnswer(CFStringRef key) {
    if (key) {
        id v = XAIGestaltMap()[(__bridge NSString *)key];
        if ([v isKindOfClass:NSString.class]) return (CFStringRef)CFRetain((__bridge CFTypeRef)v);
    }
    return orig_MGGetStringAnswer ? orig_MGGetStringAnswer(key) : NULL;
}

typedef bool (*MGGetBoolAnswer_t)(CFStringRef);
static MGGetBoolAnswer_t orig_MGGetBoolAnswer;

static bool xai_MGGetBoolAnswer(CFStringRef key) {
    if (key) {
        id v = XAIGestaltMap()[(__bridge NSString *)key];
        if ([v isKindOfClass:NSNumber.class]) return [(NSNumber *)v boolValue];
    }
    return orig_MGGetBoolAnswer ? orig_MGGetBoolAnswer(key) : false;
}

typedef int32_t (*MGGetSInt32Answer_t)(CFStringRef);
static MGGetSInt32Answer_t orig_MGGetSInt32Answer;

static int32_t xai_MGGetSInt32Answer(CFStringRef key) {
    if (key) {
        id v = XAIGestaltMap()[(__bridge NSString *)key];
        if ([v isKindOfClass:NSNumber.class]) return (int32_t)[(NSNumber *)v intValue];
    }
    return orig_MGGetSInt32Answer ? orig_MGGetSInt32Answer(key) : 0;
}

/* =====================================================================
   9. Objective-C HOOKS
   ===================================================================== */

%hook UIDevice

- (NSString *)model { return @"iPhone"; }
- (NSString *)localizedModel { return @"iPhone"; }
- (NSString *)name { return XAIDeviceName(); }
- (NSString *)systemName { return XAISystemName(); }
- (NSString *)systemVersion { return XAISystemVersion(); }

- (NSUUID *)identifierForVendor {
    static NSUUID *uuid;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        uuid = [[NSUUID alloc] initWithUUIDString:XAIVendorUUID()];
    });
    return uuid;
}

%end

%hook NSProcessInfo

- (NSOperatingSystemVersion)operatingSystemVersion { return XAIOperatingSystemVersion(); }
- (NSString *)operatingSystemVersionString { return XAIGetOSVersionString(); }
- (NSUInteger)processorCount { return (NSUInteger)XAICPUCount(); }
- (unsigned long long)physicalMemory { return XAIMemorySize(); }

- (BOOL)isOperatingSystemAtLeastVersion:(NSOperatingSystemVersion)version {
    return XAIVersionAtLeast(XAIOperatingSystemVersion(), version);
}

- (NSString *)hostName { return XAIDeviceName(); }

- (NSDictionary *)environment {
    NSDictionary *orig = %orig;
    NSMutableDictionary *env = [orig mutableCopy];
    [env removeObjectForKey:@"DYLD_INSERT_LIBRARIES"];
    [env removeObjectForKey:@"DYLD_LIBRARY_PATH"];
    [env removeObjectForKey:@"DYLD_FRAMEWORK_PATH"];
    return [env copy];
}

%end

%hook UIApplication

- (BOOL)canOpenURL:(NSURL *)url {
    if (!url) return %orig;
    static NSSet<NSString *> *blocked;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        blocked = [NSSet setWithObjects:
            @"cydia", @"sileo", @"zebra", @"filza", @"undecrypt0r",
            @"sbsettings", @"activator", @"icleaner", @"icleanerpro",
            @"cydia2", nil];
    });
    NSString *scheme = url.scheme.lowercaseString;
    if (scheme && [blocked containsObject:scheme]) return NO;
    return %orig;
}

%end

/* UIScreen chỉ giả khi mode "any" (hoặc SpoofScreen = true).
   Mode "match" chọn máy trùng đúng màn hình thật nên không cần chạm UIScreen. */
%hook UIScreen

- (CGRect)bounds {
    if (gXAIDeviceActive && gXAISpoofScreen)
        return CGRectMake(0, 0, gXAIDevice.width, gXAIDevice.height);
    return %orig;
}

- (CGRect)nativeBounds {
    if (gXAIDeviceActive && gXAISpoofScreen)
        return CGRectMake(0, 0, gXAIDevice.nativeWidth, gXAIDevice.nativeHeight);
    return %orig;
}

- (CGFloat)scale {
    if (gXAIDeviceActive && gXAISpoofScreen && gXAIDevice.scale > 0)
        return (CGFloat)gXAIDevice.scale;
    return %orig;
}

- (CGFloat)nativeScale {
    if (gXAIDeviceActive && gXAISpoofScreen && gXAIDevice.width > 0)
        return (CGFloat)gXAIDevice.nativeWidth / (CGFloat)gXAIDevice.width;
    return %orig;
}

%end

%hook NSFileManager

- (BOOL)fileExistsAtPath:(NSString *)path {
    if (XAIIsDeniedNSStringPath(path)) return NO;
    return %orig;
}

- (BOOL)fileExistsAtPath:(NSString *)path isDirectory:(BOOL *)isDirectory {
    if (XAIIsDeniedNSStringPath(path)) {
        if (isDirectory) *isDirectory = NO;
        return NO;
    }
    return %orig;
}

- (BOOL)isReadableFileAtPath:(NSString *)path {
    if (XAIIsDeniedNSStringPath(path)) return NO;
    return %orig;
}

- (BOOL)isWritableFileAtPath:(NSString *)path {
    if (XAIIsDeniedNSStringPath(path)) return NO;
    return %orig;
}

- (BOOL)isExecutableFileAtPath:(NSString *)path {
    if (XAIIsDeniedNSStringPath(path)) return NO;
    return %orig;
}

- (BOOL)createFileAtPath:(NSString *)path contents:(NSData *)data attributes:(NSDictionary *)attributes {
    if (XAIIsDeniedNSStringPath(path)) return NO;
    return %orig;
}

- (NSArray *)contentsOfDirectoryAtPath:(NSString *)path error:(NSError **)error {
    if (XAIIsDeniedNSStringPath(path)) {
        if (error) *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileNoSuchFileError userInfo:nil];
        return nil;
    }
    return %orig;
}

- (BOOL)removeItemAtPath:(NSString *)path error:(NSError **)error {
    if (XAIIsDeniedNSStringPath(path)) {
        if (error) *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileNoSuchFileError userInfo:nil];
        return NO;
    }
    return %orig;
}

%end

/* =====================================================================
   10. INSTALL
   ===================================================================== */

%ctor {
    @autoreleasepool {
        XAIConfig();          /* preload trước khi cài hook */
        XAIPrepareDevice();   /* chọn model random khớp màn hình thật */

        /* Bắt buộc: kích hoạt các %hook bên dưới (UIDevice, UIScreen, ...).
           Thiếu dòng này thì toàn bộ %hook không được cài, chỉ có hook dlsym chạy. */
        %init;

        /* sysctl family */
        XAIHookSymbol(NULL, "sysctlbyname", (void *)xai_sysctlbyname, (void **)&orig_sysctlbyname);
        XAIHookSymbol(NULL, "sysctl",       (void *)xai_sysctl,       (void **)&orig_sysctl);
        XAIHookSymbol(NULL, "uname",        (void *)xai_uname,        (void **)&orig_uname);

        /* file system */
        XAIHookSymbol(NULL, "access",  (void *)xai_access,  (void **)&orig_access);
        XAIHookSymbol(NULL, "stat",    (void *)xai_stat,    (void **)&orig_stat);
        XAIHookSymbol(NULL, "lstat",   (void *)xai_lstat,   (void **)&orig_lstat);
        XAIHookSymbol(NULL, "stat64",  (void *)xai_stat64,  (void **)&orig_stat64);
        XAIHookSymbol(NULL, "lstat64", (void *)xai_lstat64, (void **)&orig_lstat64);
        XAIHookSymbol(NULL, "fopen",   (void *)xai_fopen,   (void **)&orig_fopen);
        XAIHookSymbol(NULL, "open",    (void *)xai_open,    (void **)&orig_open);
        XAIHookSymbol(NULL, "opendir", (void *)xai_opendir, (void **)&orig_opendir);

        /* process / env / frida */
        XAIHookSymbol(NULL, "fork",              (void *)xai_fork,              (void **)&orig_fork);
        XAIHookSymbol(NULL, "system",            (void *)xai_system,            (void **)&orig_system);
        XAIHookSymbol(NULL, "popen",             (void *)xai_popen,             (void **)&orig_popen);
        XAIHookSymbol(NULL, "getenv",            (void *)xai_getenv,            (void **)&orig_getenv);
        XAIHookSymbol(NULL, "connect",           (void *)xai_connect,           (void **)&orig_connect);
        XAIHookSymbol(NULL, "pthread_getname_np",(void *)xai_pthread_getname_np,(void **)&orig_pthread_getname_np);

        /* dyld */
        XAIHookSymbol(NULL, "_dyld_image_count",           (void *)xai_dyld_image_count,           (void **)&orig_dyld_image_count);
        XAIHookSymbol(NULL, "_dyld_get_image_name",        (void *)xai_dyld_get_image_name,        (void **)&orig_dyld_get_image_name);
        XAIHookSymbol(NULL, "_dyld_get_image_header",      (void *)xai_dyld_get_image_header,      (void **)&orig_dyld_get_image_header);
        XAIHookSymbol(NULL, "_dyld_get_image_vmaddr_slide",(void *)xai_dyld_get_image_vmaddr_slide,(void **)&orig_dyld_get_image_vmaddr_slide);
        XAIHookSymbol(NULL, "dladdr",                      (void *)xai_dladdr,                      (void **)&orig_dladdr);

        /* dlopen / dlsym (cài sau cùng để không ảnh hưởng các hook phía trên) */
        XAIHookSymbol(NULL, "dlopen",           (void *)xai_dlopen,           (void **)&orig_dlopen);
        XAIHookSymbol(NULL, "dlopen_preflight", (void *)xai_dlopen_preflight, (void **)&orig_dlopen_preflight);
        XAIHookSymbol(NULL, "dlsym",            (void *)xai_dlsym,            (void **)&orig_dlsym);

        /* MobileGestalt */
        const char *mg = "/usr/lib/libMobileGestalt.dylib";
        XAIHookSymbol(mg, "MGCopyAnswer",        (void *)xai_MGCopyAnswer,        (void **)&orig_MGCopyAnswer);
        XAIHookSymbol(mg, "MGGetStringAnswer",   (void *)xai_MGGetStringAnswer,   (void **)&orig_MGGetStringAnswer);
        XAIHookSymbol(mg, "MGGetBoolAnswer",     (void *)xai_MGGetBoolAnswer,     (void **)&orig_MGGetBoolAnswer);
        XAIHookSymbol(mg, "MGGetSInt32Answer",   (void *)xai_MGGetSInt32Answer,   (void **)&orig_MGGetSInt32Answer);
    }
}
