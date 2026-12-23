#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <unistd.h>

#if __has_include(<Preferences/PSListController.h>)
#import <Preferences/PSListController.h>
#import <Preferences/PSSpecifier.h>
#else
// Fallback toi thieu neu toolchain khong kem header Preferenes
enum {
    PSGroupCell = 0,
    PSLinkCell = 1,
    PSButtonCell = 2,
    PSSwitchCell = 3,
};
@interface PSListController : UIViewController {
    NSArray *_specifiers;
}
@property (nonatomic, retain) NSArray *specifiers;
- (NSArray *)loadSpecifiersFromPlistName:(NSString *)name target:(id)target;
@end
@interface PSSpecifier : NSObject
+ (id)preferenceSpecifierNamed:(NSString *)name
                        target:(id)target
                           set:(SEL)set
                           get:(SEL)get
                        detail:(Class)detail
                          cell:(int)cell
                          edit:(Class)edit;
+ (id)groupSpecifierWithName:(NSString *)name;
- (void)setProperty:(id)value forKey:(NSString *)key;
- (id)propertyForKey:(NSString *)key;
@end
#endif

static NSString *const kDomain = @"com.xoainfo.tweak";
static NSString *const kStateName = @"com.xoainfo.tweak.state.plist";
static NSString *const kPrefsName = @"com.xoainfo.tweak.plist";

static NSArray<NSString *> *PrefsDirs(void) {
    return @[
        @"/var/mobile/Library/Preferences",
        @"/var/jb/var/mobile/Library/Preferences"
    ];
}

static NSMutableDictionary *XAILoadDict(NSString *path) {
    NSDictionary *d = [NSDictionary dictionaryWithContentsOfFile:path];
    return d ? [d mutableCopy] : [NSMutableDictionary dictionary];
}

static BOOL XAIWriteDict(NSDictionary *dict, NSString *path) {
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:dict
                                                              format:NSPropertyListXMLFormat_v1_0
                                                             options:0
                                                               error:nil];
    if (!data) return NO;
    NSString *dir = [path stringByDeletingLastPathComponent];
    if (![[NSFileManager defaultManager] fileExistsAtPath:dir]) return NO;
    BOOL ok = [data writeToFile:path atomically:YES];
    if (ok) {
        [[NSFileManager defaultManager] setAttributes:@{NSFilePosixPermissions : @0644}
                                         ofItemAtPath:path
                                                error:nil];
    }
    return ok;
}

@interface XAIDeepPrefsController : PSListController
@property (nonatomic, strong) PSSpecifier *stateSpec;
@end

@implementation XAIDeepPrefsController

#pragma mark - Specifiers

- (NSArray *)specifiers {
    if (!_specifiers) {
        NSMutableArray *list = [NSMutableArray array];

        PSSpecifier *g1 = [PSSpecifier groupSpecifierWithName:@"XAI Deep"];
        [g1 setProperty:@"Giáº£ thÃ´ng tin mÃ¡y cho app ÄÆ°á»£c chá»n trong Filter plist.\nThay Äá»i xong nhá» Respring." forKey:@"footerText"];
        [list addObject:g1];

        PSSpecifier *randCell = [PSSpecifier preferenceSpecifierNamed:@"Random mÃ¡y"
                                                               target:self
                                                                  set:@selector(setPreferenceValue:specifier:)
                                                                  get:@selector(readPreferenceValue:)
                                                               detail:Nil
                                                                 cell:PSSwitchCell
                                                                 edit:Nil];
        [randCell setProperty:@"RandomDevice" forKey:@"key"];
        [randCell setProperty:@YES forKey:@"default"];
        [list addObject:randCell];

        PSSpecifier *matchCell = [PSSpecifier preferenceSpecifierNamed:@"Chá» bá»c mÃ¡y cÃ¹ng mÃ n hÃ¬nh"
                                                                target:self
                                                                   set:@selector(setMatchValue:specifier:)
                                                                   get:@selector(readMatchValue:)
                                                                detail:Nil
                                                                  cell:PSSwitchCell
                                                                  edit:Nil];
        [matchCell setProperty:@"RandomMode" forKey:@"key"];
        [list addObject:matchCell];

        PSSpecifier *g2 = [PSSpecifier groupSpecifierWithName:@"Tráº¡ng thÃ¡i"];
        [g2 setProperty:@"Äá»c tá»« file state cá»§a tweak (sau khi app ÄÆ°á»£c hook má» láº§n Äáº§u)." forKey:@"footerText"];
        [list addObject:g2];
        self.stateSpec = [PSSpecifier groupSpecifierWithName:@""];
        [list addObject:self.stateSpec];

        PSSpecifier *g3 = [PSSpecifier groupSpecifierWithName:@"Reset"];
        [g3 setProperty:@"XoÃ¡ mÃ¡y Äang bá»c vÃ  tÄng ReseedToken Äá» láº§n má» app sau bá»c mÃ¡y khÃ¡c." forKey:@"footerText"];
        [list addObject:g3];

        PSSpecifier *resetCell = [PSSpecifier preferenceSpecifierNamed:@"â»  Reset â bá»c láº¡i mÃ¡y"
                                                                target:self
                                                                   set:NULL
                                                                   get:NULL
                                                                detail:Nil
                                                                  cell:PSButtonCell
                                                                  edit:Nil];
        [resetCell setProperty:NSStringFromSelector(@selector(resetTapped:)) forKey:@"action"];
        [list addObject:resetCell];

        PSSpecifier *respringCell = [PSSpecifier preferenceSpecifierNamed:@"â³  Respring"
                                                                   target:self
                                                                      set:NULL
                                                                      get:NULL
                                                                   detail:Nil
                                                                     cell:PSButtonCell
                                                                     edit:Nil];
        [respringCell setProperty:NSStringFromSelector(@selector(respringTapped:)) forKey:@"action"];
        [list addObject:respringCell];

        _specifiers = list;
    }
    return _specifiers;
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self refreshState];
}

- (void)refreshState {
    NSString *txt = @"ChÆ°a cÃ³ dá»¯ liá»u â má» app ÄÆ°á»£c hook má»t láº§n rá»i quay láº¡i ÄÃ¢y.";
    for (NSString *dir in PrefsDirs()) {
        NSString *path = [dir stringByAppendingPathComponent:kStateName];
        NSDictionary *st = [NSDictionary dictionaryWithContentsOfFile:path];
        if (!st) continue;
        NSString *model = st[@"Model"];
        NSString *product = st[@"ProductType"];
        if (!model.length) model = @"?";
        if (product.length && ![product isEqualToString:model]) {
            txt = [NSString stringWithFormat:@"Äang giáº£: %@ (%@)", model, product];
        } else {
            txt = [NSString stringWithFormat:@"Äang giáº£: %@", model];
        }
        break;
    }
    [self.stateSpec setProperty:txt forKey:@"footerText"];
}

#pragma mark - Read / write

- (id)readRawKey:(NSString *)key {
    CFPropertyListRef v = CFPreferencesCopyAppValue((__bridge CFStringRef)key,
                                                    (__bridge CFStringRef)kDomain);
    if (v) {
        id obj = CFBridgingRelease(v);
        return obj;
    }
    for (NSString *dir in PrefsDirs()) {
        NSDictionary *d = [NSDictionary dictionaryWithContentsOfFile:
                           [dir stringByAppendingPathComponent:kPrefsName]];
        if (d && d[key]) return d[key];
    }
    return nil;
}

- (void)writeRawKey:(NSString *)key value:(id)value {
    CFPreferencesSetAppValue((__bridge CFStringRef)key,
                             (__bridge CFPropertyListRef)value,
                             (__bridge CFStringRef)kDomain);
    CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);

    // Ghi thang vao file plist de tweak doc file thay ngay (khong cho cfprefsd flush)
    for (NSString *dir in PrefsDirs()) {
        NSString *path = [dir stringByAppendingPathComponent:kPrefsName];
        NSMutableDictionary *d = XAILoadDict(path);
        if (d) {
            d[key] = value;
            XAIWriteDict(d, path);
        }
    }
}

- (id)readPreferenceValue:(PSSpecifier *)specifier {
    NSString *key = [specifier propertyForKey:@"key"];
    id v = [self readRawKey:key];
    if (v) return v;
    return [specifier propertyForKey:@"default"];
}

- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier {
    NSString *key = [specifier propertyForKey:@"key"];
    [self writeRawKey:key value:value];
}

- (id)readMatchValue:(PSSpecifier *)specifier {
    id v = [self readRawKey:@"RandomMode"];
    if ([v isKindOfClass:[NSString class]]) {
        return @([(NSString *)v caseInsensitiveCompare:@"match"] == NSOrderedSame);
    }
    return @YES;
}

- (void)setMatchValue:(id)value specifier:(PSSpecifier *)specifier {
    BOOL on = [value boolValue];
    [self writeRawKey:@"RandomMode" value:(on ? @"match" : @"any")];
}

#pragma mark - Actions

- (void)resetTapped:(PSSpecifier *)sender {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"Reset mÃ¡y giáº£"
                                                                 message:@"XoÃ¡ mÃ¡y ÄÃ£ bá»c vÃ  bá»c láº¡i mÃ¡y má»i á» láº§n má» app káº¿ tiáº¿p?"
                                                          preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"Huá»·" style:UIAlertActionStyleCancel handler:nil]];
    __weak XAIDeepPrefsController *weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"Reset" style:UIAlertActionStyleDestructive
                                          handler:^(UIAlertAction *a) {
        [weakSelf doReset];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)doReset {
    NSInteger token = 1;
    id cur = [self readRawKey:@"ReseedToken"];
    if ([cur respondsToSelector:@selector(integerValue)]) token = [cur integerValue] + 1;
    [self writeRawKey:@"ReseedToken" value:@(token)];

    // XoÃ¡ state: model da boc + cac khoa phu (neu co)
    for (NSString *dir in PrefsDirs()) {
        NSString *statePath = [dir stringByAppendingPathComponent:kStateName];
        [[NSFileManager defaultManager] removeItemAtPath:statePath error:nil];
        // XoÃ¡ cache cfprefsd cua domain state
    }
    CFPreferencesSetAppValue(CFSTR("ReseedToken"), (__bridge CFPropertyListRef)@(token),
                             (__bridge CFStringRef)kDomain);
    CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);

    [self refreshState];

    UIAlertController *done = [UIAlertController alertControllerWithTitle:@"ÄÃ£ reset"
                                                                  message:@"Má» láº¡i app cáº§n giáº£ sáº½ bá»c mÃ¡y khÃ¡c. Respring trÆ°á»c cho cháº¯c."
                                                           preferredStyle:UIAlertControllerStyleAlert];
    [done addAction:[UIAlertAction actionWithTitle:@"ÄÃ³ng" style:UIAlertActionStyleCancel handler:nil]];
    __weak XAIDeepPrefsController *weakSelf = self;
    [done addAction:[UIAlertAction actionWithTitle:@"Respring" style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *a) {
        [weakSelf doRespring];
    }]];
    [self presentViewController:done animated:YES completion:nil];
}

- (void)respringTapped:(PSSpecifier *)sender {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"Respring"
                                                                 message:@"Khá»i Äá»ng láº¡i SpringBoard?"
                                                          preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"Huá»·" style:UIAlertActionStyleCancel handler:nil]];
    __weak XAIDeepPrefsController *weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"Respring" style:UIAlertActionStyleDestructive
                                          handler:^(UIAlertAction *a) {
        [weakSelf doRespring];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)doRespring {
    // SpringBoard chay cung user mobile -> kill duoc
    if (fork() == 0) {
        execl("/usr/bin/killall", "killall", "-9", "SpringBoard", NULL);
        _exit(0);
    }
}

@end
