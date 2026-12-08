#import <Cocoa/Cocoa.h>
#import <ApplicationServices/ApplicationServices.h>
#import <SystemConfiguration/SystemConfiguration.h>
#import <ImageIO/ImageIO.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <dlfcn.h>

// ============================================================================
// Private CoreGraphics / SkyLight Cursor APIs (dynamically loaded via dlsym)
// ============================================================================

typedef int32_t CGSConnectionID;
typedef int32_t CGSCursorID;

static CGSConnectionID (*fn_CGSMainConnectionID)(void) = NULL;
static CGError (*fn_CoreCursorUnregisterAll)(CGSConnectionID cid) = NULL;
static CGError (*fn_CoreCursorSet)(CGSConnectionID cid, CGSCursorID cursorID) = NULL;
static CGError (*fn_CoreCursorCopyImages)(CGSConnectionID cid, CGSCursorID cursorID, CFArrayRef *images, CGSize *imageSize, CGPoint *hotSpot, NSUInteger *frameCount, CGFloat *frameDuration) = NULL;
static CGError (*fn_CGSCopyRegisteredCursorImages)(CGSConnectionID cid, char *cursorName, CGSize *imageSize, CGPoint *hotSpot, NSUInteger *frameCount, CGFloat *frameDuration, CFArrayRef *imageArray) = NULL;
static CGError (*fn_CGSRegisterCursorWithImages)(CGSConnectionID cid, char *cursorName, bool setGlobally, bool instantly, CGSize cursorSize, CGPoint hotspot, NSUInteger frameCount, CGFloat frameDuration, CFArrayRef imageArray, int32_t *seed) = NULL;
static CGError (*fn_CGSSetSystemDefinedCursor)(CGSConnectionID cid, CGSCursorID cursor) = NULL;
static void (*fn_CGSSetDockCursorOverride)(CGSConnectionID cid, bool flag) = NULL;
static CGError (*fn_CGSGetRegisteredCursorDataSize)(CGSConnectionID cid, char *cursorName, size_t *size) = NULL;
static CGError (*fn_CGSSetRegisteredCursor)(CGSConnectionID cid, char *cursorName, int32_t *seed) = NULL;
static CGError (*fn_CGSShowCursor)(CGSConnectionID cid) = NULL;
static CGError (*fn_CGSHideCursor)(CGSConnectionID cid) = NULL;
static CGError (*fn_CGSGetCursorScale)(CGSConnectionID cid, float *outScale) = NULL;
static CGError (*fn_CGSSetCursorScale)(CGSConnectionID cid, float scale) = NULL;

static BOOL loadCursorAPIs(void) {
    static BOOL loaded = NO;
    static BOOL ok = NO;
    if (loaded) return ok;
    loaded = YES;

    dlopen("/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices", RTLD_NOW | RTLD_GLOBAL);
    dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW | RTLD_GLOBAL);

    fn_CGSMainConnectionID           = dlsym(RTLD_DEFAULT, "CGSMainConnectionID");
    fn_CoreCursorUnregisterAll       = dlsym(RTLD_DEFAULT, "CoreCursorUnregisterAll");
    fn_CoreCursorSet                 = dlsym(RTLD_DEFAULT, "CoreCursorSet");
    fn_CoreCursorCopyImages          = dlsym(RTLD_DEFAULT, "CoreCursorCopyImages");
    fn_CGSCopyRegisteredCursorImages = dlsym(RTLD_DEFAULT, "CGSCopyRegisteredCursorImages");
    fn_CGSRegisterCursorWithImages   = dlsym(RTLD_DEFAULT, "CGSRegisterCursorWithImages");
    fn_CGSSetSystemDefinedCursor     = dlsym(RTLD_DEFAULT, "CGSSetSystemDefinedCursor");
    fn_CGSSetDockCursorOverride      = dlsym(RTLD_DEFAULT, "CGSSetDockCursorOverride");
    fn_CGSGetRegisteredCursorDataSize= dlsym(RTLD_DEFAULT, "CGSGetRegisteredCursorDataSize");
    fn_CGSSetRegisteredCursor        = dlsym(RTLD_DEFAULT, "CGSSetRegisteredCursor");
    fn_CGSShowCursor                 = dlsym(RTLD_DEFAULT, "CGSShowCursor");
    fn_CGSHideCursor                 = dlsym(RTLD_DEFAULT, "CGSHideCursor");
    fn_CGSGetCursorScale             = dlsym(RTLD_DEFAULT, "CGSGetCursorScale");
    fn_CGSSetCursorScale             = dlsym(RTLD_DEFAULT, "CGSSetCursorScale");

    ok = (fn_CGSMainConnectionID && fn_CoreCursorUnregisterAll && fn_CoreCursorSet &&
          fn_CoreCursorCopyImages && fn_CGSCopyRegisteredCursorImages &&
          fn_CGSRegisterCursorWithImages && fn_CGSSetSystemDefinedCursor &&
          fn_CGSSetDockCursorOverride && fn_CGSGetRegisteredCursorDataSize &&
          fn_CGSSetRegisteredCursor && fn_CGSShowCursor && fn_CGSHideCursor &&
          fn_CGSGetCursorScale && fn_CGSSetCursorScale);
    return ok;
}

// ============================================================================
// Shared Preferences & Theme Registry
// ============================================================================

static NSString *const kSharedDomain      = @"com.naiwa.cursor";
static NSString *const kAppSupportDirName = @"NaiwaCursor";
static NSString *const kLaunchAgentLabel  = @"com.naiwa.cursor";
static NSString *const kPrefsActiveKey    = @"NaiwaActive";
static NSString *const kPrefsThemeKey     = @"ActiveThemeID";
static NSString *const kPrefsSizeKey      = @"NaiwaPointSize";
static NSString *const kThemeHachiware    = @"hachiware";
static NSString *const kThemeNaiwa        = @"naiwa";
static const CGFloat   kDefaultPointSize  = 44.0;
static const int32_t   kMaxCoreCursorID   = 43;
static const CGFloat   kMaxHotspotValue   = 31.99;
static NSString *const kShowWindowDistNotif = @"com.naiwa.cursor.showWindow";
static NSString *const kReloadThemeDistNotif = @"com.naiwa.cursor.reloadTheme";

static NSUserDefaults *sharedDefaults(void) {
    static NSUserDefaults *defs = nil;
    if (!defs) {
        defs = [[NSUserDefaults alloc] initWithSuiteName:kSharedDomain];
        if (!defs) defs = [NSUserDefaults standardUserDefaults];
    }
    return defs;
}

static NSString *appSupportDir(void) {
    NSArray<NSString *> *paths = NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES);
    NSString *dir = [paths.firstObject stringByAppendingPathComponent:kAppSupportDirName];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    return dir;
}

static NSString *systemDefaultBackupPath(void) {
    return [appSupportDir() stringByAppendingPathComponent:@"SystemDefault.plist"];
}

static NSString *launchAgentPath(void) {
    return [[NSHomeDirectory() stringByAppendingPathComponent:@"Library/LaunchAgents"]
            stringByAppendingPathComponent:[NSString stringWithFormat:@"%@.plist", kLaunchAgentLabel]];
}

static NSString *folderNameForTheme(NSString *themeID) {
    if ([themeID isEqualToString:kThemeNaiwa]) return @"naiwa-cursor";
    return @"hachiware-cursor";
}

static NSString *displayNameForTheme(NSString *themeID) {
    if ([themeID isEqualToString:kThemeNaiwa]) return @"奶蛙";
    return @"小八";
}

static NSString *resolveThemeDir(NSString *themeID) {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *folder = folderNameForTheme(themeID);
    NSString *bundleRes = [[NSBundle mainBundle] resourcePath];
    NSMutableArray<NSString *> *candidates = [NSMutableArray array];
    if (bundleRes) {
        [candidates addObject:[bundleRes stringByAppendingPathComponent:folder]];
    }
    NSString *execDir = [[[NSProcessInfo processInfo] arguments].firstObject stringByDeletingLastPathComponent];
    [candidates addObject:[execDir stringByAppendingPathComponent:folder]];
    [candidates addObject:[[execDir stringByDeletingLastPathComponent] stringByAppendingPathComponent:folder]];
    [candidates addObject:[[fm currentDirectoryPath] stringByAppendingPathComponent:folder]];
    [candidates addObject:[appSupportDir() stringByAppendingPathComponent:folder]];

    for (NSString *c in candidates) {
        if ([fm fileExistsAtPath:[c stringByAppendingPathComponent:@"manifest.json"]]) {
            return c;
        }
    }
    return nil;
}

static BOOL isTahoeOrLater(void) {
    return [[NSProcessInfo processInfo] operatingSystemVersion].majorVersion >= 26;
}

static NSString *savedThemeID(void) {
    NSString *t = [sharedDefaults() stringForKey:kPrefsThemeKey];
    if ([t isEqualToString:kThemeNaiwa] || [t isEqualToString:kThemeHachiware]) {
        return t;
    }
    return kThemeHachiware;
}

static void setSavedThemeID(NSString *themeID) {
    [sharedDefaults() setObject:themeID forKey:kPrefsThemeKey];
    [sharedDefaults() synchronize];
}

static CGFloat savedPointSize(void) {
    double v = [sharedDefaults() doubleForKey:kPrefsSizeKey];
    if (v >= 24.0 && v <= 96.0) return v;
    return kDefaultPointSize;
}

static void setSavedPointSize(CGFloat pt) {
    [sharedDefaults() setDouble:pt forKey:kPrefsSizeKey];
    [sharedDefaults() synchronize];
}

static BOOL isThemeActivePref(void) {
    return [sharedDefaults() boolForKey:kPrefsActiveKey];
}

static void setThemeActivePref(BOOL active) {
    [sharedDefaults() setBool:active forKey:kPrefsActiveKey];
    [sharedDefaults() synchronize];
}

// ============================================================================
// Image Utilities
// ============================================================================

static CGContextRef createSRGBContext(size_t width, size_t height) {
    if (width == 0 || height == 0) return NULL;
    CGColorSpaceRef cs = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    if (!cs) return NULL;
    CGContextRef ctx = CGBitmapContextCreate(NULL, width, height, 8, width * 4, cs,
                                             (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(cs);
    return ctx;
}

static NSData *pngDataFromCGImage(CGImageRef image) {
    if (!image) return nil;
    NSMutableData *data = [NSMutableData data];
    CGImageDestinationRef dest = CGImageDestinationCreateWithData((__bridge CFMutableDataRef)data,
                                                                  (__bridge CFStringRef)UTTypePNG.identifier,
                                                                  1, NULL);
    if (!dest) return nil;
    CGImageDestinationAddImage(dest, image, NULL);
    BOOL ok = CGImageDestinationFinalize(dest);
    CFRelease(dest);
    return ok ? data : nil;
}

static CGImageRef createScaledCGImage(CGImageRef src, size_t width, size_t height) {
    CGContextRef ctx = createSRGBContext(width, height);
    if (!ctx) return NULL;
    CGContextClearRect(ctx, CGRectMake(0, 0, width, height));
    CGContextSetInterpolationQuality(ctx, kCGInterpolationHigh);
    CGContextDrawImage(ctx, CGRectMake(0, 0, width, height), src);
    CGImageRef out = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    return out;
}

static CGImageRef createCGImageFromPNGData(NSData *data) {
    if (!data) return NULL;
    CGImageSourceRef src = CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL);
    if (!src) return NULL;
    CGImageRef img = CGImageSourceCreateImageAtIndex(src, 0, NULL);
    CFRelease(src);
    if (!img) return NULL;
    CGImageRef normalized = createScaledCGImage(img, CGImageGetWidth(img), CGImageGetHeight(img));
    CGImageRelease(img);
    return normalized;
}

static BOOL isRedPlaceholderImage(CGImageRef img) {
    if (!img) return YES;
    size_t w = CGImageGetWidth(img);
    size_t h = CGImageGetHeight(img);
    if (w == 0 || h == 0) return YES;
    if (w > 32 || h > 32) return NO;
    CGContextRef ctx = createSRGBContext(w, h);
    if (!ctx) return YES;
    CGContextDrawImage(ctx, CGRectMake(0, 0, w, h), img);
    uint8_t *bytes = (uint8_t *)CGBitmapContextGetData(ctx);
    BOOL allRed = YES;
    for (size_t i = 0; i < w * h; i++) {
        if (!(bytes[i*4] == 255 && bytes[i*4+1] == 0 && bytes[i*4+2] == 0 && bytes[i*4+3] == 255)) {
            allRed = NO;
            break;
        }
    }
    CGContextRelease(ctx);
    return allRed;
}

// ============================================================================
// System Default Backup & Restore
// ============================================================================

static NSDictionary<NSString *, NSString *> *corePDFMap(void) {
    return @{
        @"com.apple.cursor.2":  @"makealias",
        @"com.apple.cursor.3":  @"notallowed",
        @"com.apple.cursor.4":  @"busybutclickable",
        @"com.apple.cursor.5":  @"copy",
        @"com.apple.cursor.7":  @"cross",
        @"com.apple.cursor.8":  @"cross",
        @"com.apple.cursor.9":  @"screenshotwindow",
        @"com.apple.cursor.10": @"screenshotselection",
        @"com.apple.cursor.11": @"closedhand",
        @"com.apple.cursor.12": @"openhand",
        @"com.apple.cursor.13": @"pointinghand",
        @"com.apple.cursor.14": @"countinguphand",
        @"com.apple.cursor.15": @"countingdownhand",
        @"com.apple.cursor.16": @"countingupandownhand",
        @"com.apple.cursor.17": @"resizeleft",
        @"com.apple.cursor.18": @"resizeright",
        @"com.apple.cursor.19": @"resizeleftright",
        @"com.apple.cursor.20": @"cross",
        @"com.apple.cursor.21": @"resizeup",
        @"com.apple.cursor.22": @"resizedown",
        @"com.apple.cursor.23": @"resizeupdown",
        @"com.apple.cursor.24": @"contextualmenu",
        @"com.apple.cursor.25": @"poof",
        @"com.apple.cursor.26": @"ibeamhorizontal",
        @"com.apple.cursor.27": @"resizeeast",
        @"com.apple.cursor.28": @"resizeeastwest",
        @"com.apple.cursor.29": @"resizenortheast",
        @"com.apple.cursor.30": @"resizenortheastsouthwest",
        @"com.apple.cursor.31": @"resizenorth",
        @"com.apple.cursor.32": @"resizenorthsouth",
        @"com.apple.cursor.33": @"resizenorthwest",
        @"com.apple.cursor.34": @"resizenorthwestsoutheast",
        @"com.apple.cursor.35": @"resizesoutheast",
        @"com.apple.cursor.36": @"resizesouth",
        @"com.apple.cursor.37": @"resizesouthwest",
        @"com.apple.cursor.38": @"resizewest",
        @"com.apple.cursor.39": @"move",
        @"com.apple.cursor.40": @"help",
        @"com.apple.cursor.41": @"cell",
        @"com.apple.cursor.42": @"zoomin",
        @"com.apple.cursor.43": @"zoomout"
    };
}

static NSDictionary<NSString *, NSString *> *namedPDFMap(void) {
    return @{
        @"com.apple.coregraphics.Alias":    @"makealias",
        @"com.apple.coregraphics.Copy":     @"copy",
        @"com.apple.coregraphics.ArrowCtx": @"contextualmenu",
        @"com.apple.coregraphics.Move":     @"move",
        @"com.apple.coregraphics.IBeam":    @"ibeamhorizontal",
        @"com.apple.coregraphics.IBeamXOR": @"ibeamhorizontal"
    };
}

static NSDictionary *pdfCursorEntry(NSString *folder) {
    if (!folder) return nil;
    NSString *base = @"/System/Library/Frameworks/ApplicationServices.framework/Versions/A/Frameworks/HIServices.framework/Versions/A/Resources/cursors";
    NSString *dir = [base stringByAppendingPathComponent:folder];
    NSData *pdfData = [NSData dataWithContentsOfFile:[dir stringByAppendingPathComponent:@"cursor.pdf"]];
    NSDictionary *info = [NSDictionary dictionaryWithContentsOfFile:[dir stringByAppendingPathComponent:@"info.plist"]];
    if (!pdfData || !info) return nil;

    CGDataProviderRef provider = CGDataProviderCreateWithCFData((__bridge CFDataRef)pdfData);
    if (!provider) return nil;
    CGPDFDocumentRef pdf = CGPDFDocumentCreateWithProvider(provider);
    CGDataProviderRelease(provider);
    if (!pdf) return nil;

    CGPDFPageRef first = CGPDFDocumentGetPage(pdf, 1);
    if (!first) { CGPDFDocumentRelease(pdf); return nil; }

    NSInteger frames = MAX(1, [info[@"frames"] integerValue]);
    double hotX = [info[@"hotx"] doubleValue];
    double hotY = [info[@"hoty"] doubleValue];
    double delay = [info[@"delay"] doubleValue];
    size_t pageCount = CGPDFDocumentGetNumberOfPages(pdf);
    CGRect box = CGPDFPageGetBoxRect(first, kCGPDFMediaBox);
    CGSize size = CGSizeMake(box.size.width, (frames > 1 && pageCount == 1) ? box.size.height / frames : box.size.height);

    NSMutableArray<NSData *> *pngs = [NSMutableArray array];
    for (NSNumber *sc in @[@1, @2, @5]) {
        CGFloat scale = sc.doubleValue;
        size_t w = (size_t)llround(size.width * scale);
        size_t h = (size_t)llround(((frames > 1 && pageCount >= (size_t)frames) ? size.height * frames : box.size.height) * scale);
        CGContextRef ctx = createSRGBContext(w, h);
        if (!ctx) continue;
        CGContextClearRect(ctx, CGRectMake(0, 0, w, h));
        if (frames > 1 && pageCount >= (size_t)frames) {
            for (NSInteger f = 0; f < frames; f++) {
                CGPDFPageRef p = CGPDFDocumentGetPage(pdf, (size_t)(f + 1));
                if (!p) continue;
                CGContextSaveGState(ctx);
                CGContextTranslateCTM(ctx, 0, (frames - 1 - f) * size.height * scale);
                CGContextScaleCTM(ctx, scale, scale);
                CGContextDrawPDFPage(ctx, p);
                CGContextRestoreGState(ctx);
            }
        } else {
            CGContextScaleCTM(ctx, scale, scale);
            CGContextDrawPDFPage(ctx, first);
        }
        CGImageRef img = CGBitmapContextCreateImage(ctx);
        CGContextRelease(ctx);
        if (img) {
            NSData *png = pngDataFromCGImage(img);
            if (png) [pngs addObject:png];
            CGImageRelease(img);
        }
    }
    CGPDFDocumentRelease(pdf);
    if (pngs.count == 0) return nil;
    return @{
        @"FrameCount": @(frames),
        @"FrameDuration": @(delay),
        @"HotSpotX": @(hotX),
        @"HotSpotY": @(hotY),
        @"PointsWide": @(size.width),
        @"PointsHigh": @(size.height),
        @"Representations": pngs
    };
}

static NSDictionary *querySystemCursorEntry(CGSConnectionID cid, NSString *identifier) {
    NSUInteger frameCount = 0;
    CGFloat duration = 0;
    CGSize size = CGSizeZero;
    CGPoint hotSpot = CGPointZero;
    CFArrayRef outArray = NULL;
    CGError err = kCGErrorFailure;
    BOOL isCore = [identifier hasPrefix:@"com.apple.cursor."];

    if (isCore) {
        int32_t coreID = [[identifier pathExtension] intValue];
        err = fn_CoreCursorCopyImages(cid, coreID, &outArray, &size, &hotSpot, &frameCount, &duration);
    } else {
        const char *cstr = identifier.UTF8String;
        size_t dataSize = 0;
        if (fn_CGSGetRegisteredCursorDataSize(cid, (char *)cstr, &dataSize) == kCGErrorSuccess && dataSize > 0) {
            err = fn_CGSCopyRegisteredCursorImages(cid, (char *)cstr, &size, &hotSpot, &frameCount, &duration, &outArray);
        }
    }
    NSArray *images = outArray ? CFBridgingRelease(outArray) : nil;
    BOOL bad = (err != kCGErrorSuccess || images.count == 0 || size.width <= 0 || size.height <= 0 || frameCount == 0);
    if (!bad) {
        CGImageRef first = (__bridge CGImageRef)images.firstObject;
        if (isRedPlaceholderImage(first) || CGImageGetWidth(first) < (size_t)size.width || CGImageGetHeight(first) < (size_t)size.height) {
            bad = YES;
        }
    }
    if (bad) {
        NSString *folder = isCore ? corePDFMap()[identifier] : namedPDFMap()[identifier];
        return pdfCursorEntry(folder);
    }

    NSMutableArray<NSData *> *pngs = [NSMutableArray array];
    for (id obj in images) {
        CGImageRef raw = (__bridge CGImageRef)obj;
        CGImageRef norm = createScaledCGImage(raw, CGImageGetWidth(raw), CGImageGetHeight(raw));
        if (norm) {
            NSData *png = pngDataFromCGImage(norm);
            if (png) [pngs addObject:png];
            CGImageRelease(norm);
        }
    }
    if (pngs.count == 0) return nil;
    return @{
        @"FrameCount": @(frameCount),
        @"FrameDuration": @(duration),
        @"HotSpotX": @(hotSpot.x),
        @"HotSpotY": @(hotSpot.y),
        @"PointsWide": @(size.width),
        @"PointsHigh": @(size.height),
        @"Representations": pngs
    };
}

static BOOL ensureSystemDefaultBackup(void) {
    NSString *path = systemDefaultBackupPath();
    if ([[NSFileManager defaultManager] fileExistsAtPath:path]) {
        return YES;
    }
    if (!loadCursorAPIs()) return NO;
    CGSConnectionID cid = fn_CGSMainConnectionID();
    if (cid == 0) return NO;

    fn_CoreCursorUnregisterAll(cid);
    for (int32_t i = 0; i <= kMaxCoreCursorID; i++) {
        fn_CoreCursorSet(cid, i);
    }

    float originalScale = 1.0f;
    if (fn_CGSGetCursorScale(cid, &originalScale) != kCGErrorSuccess || originalScale <= 0 || originalScale >= 16.0f) {
        originalScale = 1.0f;
    }

    fn_CGSHideCursor(cid);
    fn_CGSSetCursorScale(cid, 1.0f);

    NSMutableDictionary<NSString *, NSDictionary *> *cursors = [NSMutableDictionary dictionary];
    NSArray<NSString *> *defaultNames = @[
        @"com.apple.coregraphics.Arrow",
        @"com.apple.coregraphics.ArrowS",
        @"com.apple.coregraphics.IBeam",
        @"com.apple.coregraphics.IBeamS",
        @"com.apple.coregraphics.Alias",
        @"com.apple.coregraphics.Copy",
        @"com.apple.coregraphics.Move",
        @"com.apple.coregraphics.ArrowCtx",
        @"com.apple.coregraphics.Wait"
    ];
    for (NSString *ident in defaultNames) {
        NSDictionary *entry = querySystemCursorEntry(cid, ident);
        if (entry) cursors[ident] = entry;
    }
    for (int32_t i = 0; i <= kMaxCoreCursorID; i++) {
        if (i == 0 || i == 1 || i == 8) continue;
        fn_CoreCursorSet(cid, i);
        NSString *ident = [NSString stringWithFormat:@"com.apple.cursor.%d", i];
        NSDictionary *entry = querySystemCursorEntry(cid, ident);
        if (entry) cursors[ident] = entry;
    }

    fn_CGSSetCursorScale(cid, originalScale);
    fn_CGSSetSystemDefinedCursor(cid, 0);
    fn_CGSShowCursor(cid);

    if (cursors.count == 0) return NO;
    NSDictionary *root = @{@"Cursors": cursors, @"CreatedAt": [NSDate date]};
    NSData *plistData = [NSPropertyListSerialization dataWithPropertyList:root
                                                                   format:NSPropertyListBinaryFormat_v1_0
                                                                  options:0
                                                                    error:nil];
    if (!plistData) return NO;
    return [plistData writeToFile:path atomically:YES];
}

// ============================================================================
// Registration Helpers (macOS 26 Tahoe + Browser Aliases)
// ============================================================================

static NSDictionary<NSString *, NSArray<NSString *> *> *browserAliasMap(void) {
    return @{
        @"com.apple.coregraphics.Arrow":    @[@"com.apple.cursor.0"],
        @"com.apple.cursor.0":              @[@"com.apple.coregraphics.Arrow"],
        @"com.apple.coregraphics.IBeam":    @[@"com.apple.cursor.1"],
        @"com.apple.cursor.1":              @[@"com.apple.coregraphics.IBeam"],
        @"com.apple.coregraphics.Alias":    @[@"com.apple.cursor.2"],
        @"com.apple.cursor.2":              @[@"com.apple.coregraphics.Alias"],
        @"com.apple.cursor.3":              @[@"com.apple.coregraphics.NotAllowed"],
        @"com.apple.coregraphics.Wait":     @[@"com.apple.cursor.4"],
        @"com.apple.cursor.4":              @[@"com.apple.coregraphics.Wait"],
        @"com.apple.coregraphics.Copy":     @[@"com.apple.cursor.5"],
        @"com.apple.cursor.5":              @[@"com.apple.coregraphics.Copy"],
        @"com.apple.cursor.7":              @[@"com.apple.cursor.20"],
        @"com.apple.cursor.8":              @[@"com.apple.cursor.20"],
        @"com.apple.cursor.20":             @[@"com.apple.cursor.7"],
        @"com.apple.cursor.9":              @[@"com.apple.coregraphics.ScreenshotWindow"],
        @"com.apple.cursor.10":             @[@"com.apple.coregraphics.ScreenshotSelection"],
        @"com.apple.cursor.11":             @[@"com.apple.coregraphics.ClosedHand"],
        @"com.apple.cursor.12":             @[@"com.apple.coregraphics.OpenHand"],
        @"com.apple.cursor.13":             @[@"com.apple.coregraphics.PointingHand"],
        @"com.apple.cursor.14":             @[@"com.apple.coregraphics.CountingUpHand"],
        @"com.apple.cursor.15":             @[@"com.apple.coregraphics.CountingDownHand"],
        @"com.apple.cursor.16":             @[@"com.apple.coregraphics.CountingUpAndDownHand"],
        @"com.apple.cursor.17":             @[@"com.apple.coregraphics.ResizeLeft"],
        @"com.apple.cursor.18":             @[@"com.apple.coregraphics.ResizeRight"],
        @"com.apple.cursor.19":             @[@"com.apple.coregraphics.ResizeLeftRight"],
        @"com.apple.cursor.21":             @[@"com.apple.coregraphics.ResizeUp"],
        @"com.apple.cursor.22":             @[@"com.apple.coregraphics.ResizeDown"],
        @"com.apple.cursor.23":             @[@"com.apple.coregraphics.ResizeUpDown"],
        @"com.apple.cursor.24":             @[@"com.apple.coregraphics.ArrowCtx"],
        @"com.apple.coregraphics.ArrowCtx": @[@"com.apple.cursor.24"],
        @"com.apple.cursor.25":             @[@"com.apple.coregraphics.Poof"],
        @"com.apple.cursor.26":             @[@"com.apple.coregraphics.IBeamH"],
        @"com.apple.cursor.27":             @[@"com.apple.coregraphics.WindowResizeEast"],
        @"com.apple.cursor.28":             @[@"com.apple.coregraphics.WindowResizeEastWest"],
        @"com.apple.cursor.29":             @[@"com.apple.coregraphics.WindowResizeNortheast"],
        @"com.apple.cursor.30":             @[@"com.apple.coregraphics.WindowResizeNortheastSouthwest"],
        @"com.apple.cursor.31":             @[@"com.apple.coregraphics.WindowResizeNorth"],
        @"com.apple.cursor.32":             @[@"com.apple.coregraphics.WindowResizeNorthSouth"],
        @"com.apple.cursor.33":             @[@"com.apple.coregraphics.WindowResizeNorthwest"],
        @"com.apple.cursor.34":             @[@"com.apple.coregraphics.WindowResizeNorthwestSoutheast"],
        @"com.apple.cursor.35":             @[@"com.apple.coregraphics.WindowResizeSoutheast"],
        @"com.apple.cursor.36":             @[@"com.apple.coregraphics.WindowResizeSouth"],
        @"com.apple.cursor.37":             @[@"com.apple.coregraphics.WindowResizeSouthwest"],
        @"com.apple.cursor.38":             @[@"com.apple.coregraphics.WindowResizeWest"],
        @"com.apple.coregraphics.Move":     @[@"com.apple.cursor.39"],
        @"com.apple.cursor.39":             @[@"com.apple.coregraphics.Move"],
        @"com.apple.cursor.40":             @[@"com.apple.coregraphics.Help"],
        @"com.apple.cursor.41":             @[@"com.apple.coregraphics.Cell"],
        @"com.apple.cursor.42":             @[@"com.apple.coregraphics.ZoomIn"],
        @"com.apple.cursor.43":             @[@"com.apple.coregraphics.ZoomOut"]
    };
}

static NSArray<NSString *> *tahoeAliasesFor(NSString *identifier) {
    if (!isTahoeOrLater()) return @[];
    if ([identifier isEqualToString:@"com.apple.coregraphics.Arrow"]) return @[@"com.apple.coregraphics.ArrowS"];
    if ([identifier isEqualToString:@"com.apple.coregraphics.IBeam"]) return @[@"com.apple.coregraphics.IBeamS"];
    if ([identifier isEqualToString:@"com.apple.coregraphics.ArrowS"]) return @[@"com.apple.coregraphics.Arrow"];
    if ([identifier isEqualToString:@"com.apple.coregraphics.IBeamS"]) return @[@"com.apple.coregraphics.IBeam"];
    return @[];
}

static BOOL registerSingleCursor(CGSConnectionID cid, NSString *identifier,
                                 CGSize size, CGPoint hotSpot,
                                 NSUInteger frameCount, CGFloat frameDuration,
                                 NSArray *cgImages) {
    if (cgImages.count == 0 || frameCount == 0 || size.width <= 0 || size.height <= 0) return NO;
    int32_t seed = 0;
    CGError err = fn_CGSRegisterCursorWithImages(cid, (char *)identifier.UTF8String,
                                                 true, true,
                                                 size, hotSpot,
                                                 frameCount, frameDuration,
                                                 (__bridge CFArrayRef)cgImages, &seed);
    if (err != kCGErrorSuccess) return NO;
    fn_CGSSetRegisteredCursor(cid, (char *)identifier.UTF8String, &seed);
    return YES;
}

static void registerWithAliases(CGSConnectionID cid, NSString *identifier,
                                CGSize size, CGPoint hotSpot,
                                NSUInteger frameCount, CGFloat frameDuration,
                                NSArray *cgImages, NSSet<NSString *> *explicitKeys) {
    if (!registerSingleCursor(cid, identifier, size, hotSpot, frameCount, frameDuration, cgImages)) return;
    NSMutableArray<NSString *> *aliases = [NSMutableArray array];
    [aliases addObjectsFromArray:tahoeAliasesFor(identifier)];
    NSArray<NSString *> *bAliases = browserAliasMap()[identifier];
    if (bAliases) [aliases addObjectsFromArray:bAliases];
    for (NSString *alias in aliases) {
        if ([explicitKeys containsObject:alias]) continue;
        registerSingleCursor(cid, alias, size, hotSpot, frameCount, frameDuration, cgImages);
    }
}

static void applySavedEntry(CGSConnectionID cid, NSString *identifier, NSDictionary *entry, NSSet<NSString *> *explicitKeys) {
    NSArray<NSData *> *reps = entry[@"Representations"];
    if (![reps isKindOfClass:[NSArray class]] || reps.count == 0) return;
    NSMutableArray *imgs = [NSMutableArray array];
    for (NSData *png in reps) {
        CGImageRef img = createCGImageFromPNGData(png);
        if (img) [imgs addObject:CFBridgingRelease(img)];
    }
    if (imgs.count == 0) return;
    CGSize size = CGSizeMake([entry[@"PointsWide"] doubleValue], [entry[@"PointsHigh"] doubleValue]);
    CGPoint hot = CGPointMake([entry[@"HotSpotX"] doubleValue], [entry[@"HotSpotY"] doubleValue]);
    NSUInteger frames = MAX(1, [entry[@"FrameCount"] unsignedIntegerValue]);
    CGFloat dur = [entry[@"FrameDuration"] doubleValue];
    registerWithAliases(cid, identifier, size, hot, frames, dur, imgs, explicitKeys);
}

static void nudgeCursorScale(CGSConnectionID cid) {
    float scale = 1.0f;
    if (fn_CGSGetCursorScale(cid, &scale) == kCGErrorSuccess && scale > 0) {
        fn_CGSSetCursorScale(cid, scale + 0.1f);
        fn_CGSSetCursorScale(cid, scale);
    }
}

// ============================================================================
// Apply Theme & Restore Default
// ============================================================================

static NSDictionary<NSString *, NSArray<NSString *> *> *standardMacMapping(void) {
    return @{
        @"normal_select.png": @[
            @"com.apple.coregraphics.Arrow",
            @"com.apple.coregraphics.ArrowS",
            @"com.apple.cursor.0",
            @"com.apple.coregraphics.ArrowCtx",
            @"com.apple.cursor.24",
            @"com.apple.coregraphics.Alias",
            @"com.apple.cursor.2",
            @"com.apple.coregraphics.Copy",
            @"com.apple.cursor.5"
        ],
        @"text_select.png": @[
            @"com.apple.coregraphics.IBeam",
            @"com.apple.coregraphics.IBeamS",
            @"com.apple.coregraphics.IBeamXOR",
            @"com.apple.cursor.1",
            @"com.apple.cursor.26"
        ],
        @"link_select.png": @[
            @"com.apple.cursor.13",
            @"com.apple.cursor.14",
            @"com.apple.cursor.15",
            @"com.apple.cursor.16"
        ],
        @"move.png": @[
            @"com.apple.cursor.12",
            @"com.apple.cursor.11",
            @"com.apple.coregraphics.Move",
            @"com.apple.cursor.39"
        ],
        @"working_in_background.png": @[@"com.apple.cursor.4"],
        @"busy.png": @[@"com.apple.coregraphics.Wait"],
        @"vertical_resize.png": @[
            @"com.apple.cursor.21", @"com.apple.cursor.22", @"com.apple.cursor.23",
            @"com.apple.cursor.31", @"com.apple.cursor.32", @"com.apple.cursor.36"
        ],
        @"horizontal_resize.png": @[
            @"com.apple.cursor.17", @"com.apple.cursor.18", @"com.apple.cursor.19",
            @"com.apple.cursor.27", @"com.apple.cursor.28", @"com.apple.cursor.38"
        ],
        @"diagonal_resize_nwse.png": @[@"com.apple.cursor.33", @"com.apple.cursor.34", @"com.apple.cursor.35"],
        @"diagonal_resize_nesw.png": @[@"com.apple.cursor.29", @"com.apple.cursor.30", @"com.apple.cursor.37"],
        @"help_select.png": @[@"com.apple.cursor.40"],
        @"unavailable.png": @[@"com.apple.cursor.3"],
        @"precision_select.png": @[
            @"com.apple.cursor.7", @"com.apple.cursor.8", @"com.apple.cursor.10",
            @"com.apple.cursor.20", @"com.apple.cursor.41",
            @"com.apple.cursor.42", @"com.apple.cursor.43"
        ]
    };
}

static BOOL applyThemeCursorsInternal(NSString *themeID, CGFloat pointSize, BOOL isReapply, NSString **errorOut) {
    if (!loadCursorAPIs()) {
        if (errorOut) *errorOut = @"无法加载 macOS CoreGraphics 光标接口。";
        return NO;
    }
    NSString *assetsDir = resolveThemeDir(themeID);
    if (!assetsDir) {
        if (errorOut) *errorOut = [NSString stringWithFormat:@"未找到主题 %@ 的素材目录。", themeID];
        return NO;
    }
    if (!isReapply) {
        ensureSystemDefaultBackup();
    }

    NSData *manifestData = [NSData dataWithContentsOfFile:[assetsDir stringByAppendingPathComponent:@"manifest.json"]];
    NSDictionary *manifest = manifestData ? [NSJSONSerialization JSONObjectWithData:manifestData options:0 error:nil] : nil;
    NSArray<NSDictionary *> *states = manifest[@"states"];
    if (![states isKindOfClass:[NSArray class]] || states.count == 0) {
        if (errorOut) *errorOut = @"manifest.json 解析失败。";
        return NO;
    }

    NSString *mastersDir = [assetsDir stringByAppendingPathComponent:@"cursor_assets/masters"];
    NSDictionary<NSString *, NSArray<NSString *> *> *mapping = standardMacMapping();

    NSMutableSet<NSString *> *allExplicitKeys = [NSMutableSet set];
    for (NSArray<NSString *> *list in mapping.allValues) {
        [allExplicitKeys addObjectsFromArray:list];
    }

    NSMutableArray<NSDictionary *> *prepared = [NSMutableArray array];
    for (NSDictionary *st in states) {
        NSString *master = st[@"master"];
        NSArray<NSString *> *targets = mapping[master];
        if (!targets) continue;

        NSString *imgPath = [mastersDir stringByAppendingPathComponent:master];
        NSData *pngData = [NSData dataWithContentsOfFile:imgPath];
        if (!pngData) continue;

        CGImageSourceRef src = CGImageSourceCreateWithData((__bridge CFDataRef)pngData, NULL);
        if (!src) continue;
        CGImageRef baseImg = CGImageSourceCreateImageAtIndex(src, 0, NULL);
        CFRelease(src);
        if (!baseImg) continue;

        NSMutableArray *reps = [NSMutableArray array];
        for (NSNumber *sc in @[@1, @2, @4]) {
            size_t px = (size_t)llround(pointSize * sc.doubleValue);
            CGImageRef scaled = createScaledCGImage(baseImg, px, px);
            if (scaled) [reps addObject:CFBridgingRelease(scaled)];
        }
        CGImageRelease(baseImg);
        if (reps.count == 0) continue;

        NSArray<NSNumber *> *hs = st[@"hotspot_256"];
        CGFloat hx = (hs.count == 2) ? (hs[0].doubleValue / 256.0 * pointSize) : 0.0;
        CGFloat hy = (hs.count == 2) ? (hs[1].doubleValue / 256.0 * pointSize) : 0.0;
        CGFloat maxHot = fmin(pointSize - 1.0, kMaxHotspotValue);
        hx = fmax(0.0, fmin(maxHot, hx));
        hy = fmax(0.0, fmin(maxHot, hy));

        [prepared addObject:@{
            @"targets": targets,
            @"images": reps,
            @"hotX": @(hx),
            @"hotY": @(hy)
        }];
    }

    if (prepared.count == 0) {
        if (errorOut) *errorOut = @"未能加载主题光标图片。";
        return NO;
    }

    CGSConnectionID cid = fn_CGSMainConnectionID();
    if (cid == 0) {
        if (errorOut) *errorOut = @"无法连接 macOS WindowServer。";
        return NO;
    }

    if (!isReapply) {
        fn_CGSHideCursor(cid);
        fn_CoreCursorUnregisterAll(cid);
        for (int32_t i = 0; i <= kMaxCoreCursorID; i++) {
            fn_CoreCursorSet(cid, i);
        }

        NSDictionary *backupRoot = [NSDictionary dictionaryWithContentsOfFile:systemDefaultBackupPath()];
        NSDictionary *backupCursors = backupRoot[@"Cursors"];
        if ([backupCursors isKindOfClass:[NSDictionary class]]) {
            NSSet *backupKeys = [NSSet setWithArray:backupCursors.allKeys];
            for (NSString *key in backupCursors) {
                applySavedEntry(cid, key, backupCursors[key], backupKeys);
            }
        }
    }

    CGSize ptSize = CGSizeMake(pointSize, pointSize);
    NSUInteger registeredCount = 0;
    for (NSDictionary *item in prepared) {
        NSArray<NSString *> *targets = item[@"targets"];
        NSArray *reps = item[@"images"];
        CGPoint hot = CGPointMake([item[@"hotX"] doubleValue], [item[@"hotY"] doubleValue]);
        for (NSString *ident in targets) {
            registerWithAliases(cid, ident, ptSize, hot, 1, 0.0, reps, allExplicitKeys);
            registeredCount++;
        }
    }

    if (!isReapply) {
        for (NSString *ident in allExplicitKeys) {
            int32_t seed = 0;
            fn_CGSSetRegisteredCursor(cid, (char *)ident.UTF8String, &seed);
            for (NSString *alias in browserAliasMap()[ident]) {
                fn_CGSSetRegisteredCursor(cid, (char *)alias.UTF8String, &seed);
            }
        }
    }

    fn_CGSSetDockCursorOverride(cid, false);
    if (!isReapply) {
        nudgeCursorScale(cid);
        fn_CGSSetSystemDefinedCursor(cid, 0);
        fn_CGSShowCursor(cid);
    }

    setSavedThemeID(themeID);
    setSavedPointSize(pointSize);
    setThemeActivePref(YES);

    NSLog(@"Applied theme=%@ (%lu targets, %.0fpt, reapply=%@)", themeID, (unsigned long)registeredCount, pointSize, isReapply ? @"YES" : @"NO");
    return YES;
}

static BOOL applyThemeCursors(NSString *themeID, CGFloat pointSize, NSString **errorOut) {
    return applyThemeCursorsInternal(themeID, pointSize, NO, errorOut);
}

static BOOL reapplyThemeCursorsSilent(NSString *themeID, CGFloat pointSize) {
    return applyThemeCursorsInternal(themeID, pointSize, YES, nil);
}

static BOOL areThemeCursorsIntact(CGFloat expectedPointSize) {
    if (!loadCursorAPIs()) return YES;
    CGSConnectionID cid = fn_CGSMainConnectionID();
    if (cid == 0) return YES;

    int32_t probeIDs[2] = {13, 0};
    for (int k = 0; k < 2; k++) {
        CFArrayRef arr = NULL;
        CGSize sz = CGSizeZero;
        CGPoint hs = CGPointZero;
        NSUInteger fc = 0;
        CGFloat dur = 0;
        CGError e = fn_CoreCursorCopyImages(cid, probeIDs[k], &arr, &sz, &hs, &fc, &dur);
        if (arr) CFRelease(arr);
        if (e != kCGErrorSuccess) return NO;
        if (fabs(sz.width - expectedPointSize) > 0.5 || fabs(sz.height - expectedPointSize) > 0.5) {
            return NO;
        }
        if (probeIDs[k] == 13 && fabs(expectedPointSize - 32.0) < 0.5 && fabs(hs.x - 13.0) < 0.2 && fabs(hs.y - 8.0) < 0.2) {
            return NO;
        }
    }
    return YES;
}

static BOOL restoreDefaultCursors(NSString **errorOut) {
    if (!loadCursorAPIs()) {
        if (errorOut) *errorOut = @"无法加载 macOS CoreGraphics 光标接口。";
        return NO;
    }
    CGSConnectionID cid = fn_CGSMainConnectionID();
    if (cid == 0) {
        if (errorOut) *errorOut = @"无法连接 macOS WindowServer。";
        return NO;
    }

    fn_CGSHideCursor(cid);
    fn_CoreCursorUnregisterAll(cid);
    for (int32_t i = 0; i <= kMaxCoreCursorID; i++) {
        fn_CoreCursorSet(cid, i);
    }

    NSDictionary *backupRoot = [NSDictionary dictionaryWithContentsOfFile:systemDefaultBackupPath()];
    NSDictionary *backupCursors = backupRoot[@"Cursors"];
    if ([backupCursors isKindOfClass:[NSDictionary class]] && backupCursors.count > 0) {
        NSSet *backupKeys = [NSSet setWithArray:backupCursors.allKeys];
        for (NSString *key in backupCursors) {
            applySavedEntry(cid, key, backupCursors[key], backupKeys);
        }
    }

    fn_CGSSetDockCursorOverride(cid, false);
    nudgeCursorScale(cid);
    fn_CGSSetSystemDefinedCursor(cid, 0);
    fn_CGSShowCursor(cid);

    setThemeActivePref(NO);
    NSLog(@"Restored system default cursors.");
    return YES;
}

// ============================================================================
// LaunchAgent Auto-Start Helper (Optional, User-Controlled in UI)
// ============================================================================

static BOOL isAutoStartEnabled(void) {
    return [[NSFileManager defaultManager] fileExistsAtPath:launchAgentPath()];
}

static BOOL setAutoStartEnabled(BOOL enable) {
    NSString *plistPath = launchAgentPath();
    NSFileManager *fm = [NSFileManager defaultManager];
    if (!enable) {
        [fm removeItemAtPath:plistPath error:nil];
        return YES;
    }
    NSString *dir = [plistPath stringByDeletingLastPathComponent];
    [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    NSString *execPath = [[NSProcessInfo processInfo] arguments].firstObject;
    NSDictionary *plist = @{
        @"Label": kLaunchAgentLabel,
        @"ProgramArguments": @[execPath, @"--menubar"],
        @"RunAtLoad": @YES,
        @"KeepAlive": @NO,
        @"StandardOutPath": @"/tmp/naiwa-cursor.log",
        @"StandardErrorPath": @"/tmp/naiwa-cursor.log"
    };
    return [plist writeToFile:plistPath atomically:YES];
}

// ============================================================================
// Native macOS Multi-Theme Control Panel UI + Menu Bar Guardian
// ============================================================================

@interface CursorStudioAppDelegate : NSObject <NSApplicationDelegate, NSWindowDelegate>
@property (assign) BOOL startInMenubarOnly;
@property (strong) NSWindow *window;
@property (strong) NSImageView *iconView;
@property (strong) NSTextField *titleLabel;
@property (strong) NSTextField *statusLabel;
@property (strong) NSSegmentedControl *themeControl;
@property (strong) NSSegmentedControl *sizeControl;
@property (strong) NSButton *applyBtn;
@property (strong) NSButton *autoStartCheckbox;
@property (strong) NSStatusItem *statusItem;
@property (strong) NSTimer *watchdogTimer;
@property (assign) SCDynamicStoreRef consoleStore;
@property (assign) CFRunLoopSourceRef consoleRunLoopSource;
@property (assign) BOOL isReapplying;
@end

static void handleDisplayReconfig(CGDirectDisplayID display, CGDisplayChangeSummaryFlags flags, void *userInfo) {
    (void)display; (void)userInfo;
    if (flags & kCGDisplayBeginConfigurationFlag) return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (isThemeActivePref()) {
            reapplyThemeCursorsSilent(savedThemeID(), savedPointSize());
        }
    });
}

static void handleConsoleUserChanged(SCDynamicStoreRef store, CFArrayRef changedKeys, void *info) {
    (void)changedKeys; (void)info;
    CFStringRef user = SCDynamicStoreCopyConsoleUser(store, NULL, NULL);
    if (!user) return;
    BOOL isLoginWindow = CFEqual(user, CFSTR("loginwindow"));
    CFRelease(user);
    if (isLoginWindow) return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (isThemeActivePref()) {
            reapplyThemeCursorsSilent(savedThemeID(), savedPointSize());
        }
    });
}

@implementation CursorStudioAppDelegate

- (NSArray<NSNumber *> *)sizeOptions {
    return @[@32.0, @44.0, @56.0, @68.0];
}

- (NSArray<NSString *> *)themeOptions {
    return @[kThemeHachiware, kThemeNaiwa];
}

- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    (void)notification;
    ensureSystemDefaultBackup();

    NSRect frame = NSMakeRect(0, 0, 430, 354);
    self.window = [[NSWindow alloc] initWithContentRect:frame
                                              styleMask:(NSWindowStyleMaskTitled |
                                                         NSWindowStyleMaskClosable |
                                                         NSWindowStyleMaskMiniaturizable)
                                                backing:NSBackingStoreBuffered
                                                  defer:NO];
    self.window.title = @"萌宠鼠标指针 · 小八 / 奶蛙";
    self.window.delegate = self;
    self.window.releasedWhenClosed = NO;
    [self.window center];

    NSView *content = self.window.contentView;

    // Header Icon
    self.iconView = [[NSImageView alloc] initWithFrame:NSMakeRect(24, 254, 76, 76)];
    self.iconView.imageScaling = NSImageScaleProportionallyUpOrDown;
    [content addSubview:self.iconView];

    // Title
    self.titleLabel = [NSTextField labelWithString:@"小八鼠标指针套装"];
    self.titleLabel.frame = NSMakeRect(114, 294, 292, 26);
    self.titleLabel.font = [NSFont systemFontOfSize:19 weight:NSFontWeightSemibold];
    [content addSubview:self.titleLabel];

    // Subtitle / Status
    self.statusLabel = [NSTextField labelWithString:@""];
    self.statusLabel.frame = NSMakeRect(114, 268, 292, 20);
    self.statusLabel.font = [NSFont systemFontOfSize:13 weight:NSFontWeightMedium];
    [content addSubview:self.statusLabel];

    // Theme Picker
    NSTextField *themeTitle = [NSTextField labelWithString:@"指针皮肤主题："];
    themeTitle.frame = NSMakeRect(24, 212, 108, 22);
    themeTitle.font = [NSFont systemFontOfSize:13];
    [content addSubview:themeTitle];

    self.themeControl = [NSSegmentedControl segmentedControlWithLabels:@[@"小八 (Hachiware)", @"奶蛙 (Naiwa)"]
                                                          trackingMode:NSSegmentSwitchTrackingSelectOne
                                                                target:self
                                                                action:@selector(themeChanged:)];
    self.themeControl.frame = NSMakeRect(132, 209, 274, 28);
    [content addSubview:self.themeControl];

    // Size Picker
    NSTextField *sizeTitle = [NSTextField labelWithString:@"指针显示大小："];
    sizeTitle.frame = NSMakeRect(24, 168, 108, 22);
    sizeTitle.font = [NSFont systemFontOfSize:13];
    [content addSubview:sizeTitle];

    self.sizeControl = [NSSegmentedControl segmentedControlWithLabels:@[@"小 (32)", @"标准 (44)", @"大 (56)", @"超大 (68)"]
                                                         trackingMode:NSSegmentSwitchTrackingSelectOne
                                                               target:self
                                                               action:@selector(sizeChanged:)];
    self.sizeControl.frame = NSMakeRect(132, 165, 274, 28);
    [content addSubview:self.sizeControl];

    // Primary Action Buttons
    self.applyBtn = [NSButton buttonWithTitle:@"启用小八指针" target:self action:@selector(onApply:)];
    self.applyBtn.frame = NSMakeRect(24, 108, 186, 38);
    self.applyBtn.bezelStyle = NSBezelStyleRounded;
    self.applyBtn.keyEquivalent = @"\r";
    [content addSubview:self.applyBtn];

    NSButton *restoreBtn = [NSButton buttonWithTitle:@"恢复系统默认" target:self action:@selector(onRestore:)];
    restoreBtn.frame = NSMakeRect(220, 108, 186, 38);
    restoreBtn.bezelStyle = NSBezelStyleRounded;
    [content addSubview:restoreBtn];

    // Auto-start Checkbox
    self.autoStartCheckbox = [NSButton checkboxWithTitle:@"开机登录时自动重新应用当前指针皮肤"
                                                  target:self
                                                  action:@selector(onToggleAutoStart:)];
    self.autoStartCheckbox.frame = NSMakeRect(24, 64, 382, 24);
    self.autoStartCheckbox.font = [NSFont systemFontOfSize:13];
    [content addSubview:self.autoStartCheckbox];

    // Preview Overview Button & Footer
    NSButton *previewBtn = [NSButton buttonWithTitle:@"查看当前主题总览图" target:self action:@selector(onOpenOverview:)];
    previewBtn.frame = NSMakeRect(24, 20, 160, 28);
    previewBtn.bezelStyle = NSBezelStyleRounded;
    previewBtn.controlSize = NSControlSizeSmall;
    [content addSubview:previewBtn];

    NSTextField *footer = [NSTextField labelWithString:@"菜单栏守护中 · 息屏亮屏自动补回"];
    footer.frame = NSMakeRect(190, 24, 216, 18);
    footer.alignment = NSTextAlignmentRight;
    footer.font = [NSFont systemFontOfSize:11];
    footer.textColor = [NSColor secondaryLabelColor];
    [content addSubview:footer];

    [self setupStatusItem];
    [self setupSystemMonitors];

    if (isThemeActivePref()) {
        reapplyThemeCursorsSilent(savedThemeID(), savedPointSize());
    }

    [self refreshUI];
    if (self.startInMenubarOnly) {
        [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
    } else {
        [self showSettingsWindow];
    }
}

- (void)setupStatusItem {
    self.statusItem = [[NSStatusBar systemStatusBar] statusItemWithLength:NSSquareStatusItemLength];
    [self updateStatusItemIconAndMenu];
}

- (void)updateStatusItemIconAndMenu {
    NSString *theme = savedThemeID();
    NSString *tName = displayNameForTheme(theme);
    CGFloat pt = savedPointSize();
    BOOL active = isThemeActivePref();

    NSString *dir = resolveThemeDir(theme);
    NSString *iconPath = [dir stringByAppendingPathComponent:@"cursor_assets/masters/normal_select.png"];
    NSImage *img = [[NSImage alloc] initWithContentsOfFile:iconPath];
    if (img) {
        img.size = NSMakeSize(18, 18);
        self.statusItem.button.image = img;
        self.statusItem.button.toolTip = [NSString stringWithFormat:@"%@鼠标指针（点击切换或修复）", tName];
    } else {
        self.statusItem.button.title = @"八";
    }

    NSMenu *menu = [[NSMenu alloc] init];
    NSString *statusText = active
        ? [NSString stringWithFormat:@"● 已启用「%@」%.0fpt · 自动守护中", tName, pt]
        : @"○ 当前为 macOS 系统默认指针";
    NSMenuItem *statusItemRow = [[NSMenuItem alloc] initWithTitle:statusText action:nil keyEquivalent:@""];
    statusItemRow.enabled = NO;
    [menu addItem:statusItemRow];
    [menu addItem:[NSMenuItem separatorItem]];

    NSMenuItem *refreshItem = [[NSMenuItem alloc] initWithTitle:@"立即刷新全部指针（修复按钮小手）"
                                                         action:@selector(onMenuRefresh:)
                                                  keyEquivalent:@"r"];
    refreshItem.target = self;
    [menu addItem:refreshItem];

    NSMenuItem *hachiItem = [[NSMenuItem alloc] initWithTitle:@"切换为 小八 (Hachiware)"
                                                       action:@selector(onMenuSwitchHachiware:)
                                                keyEquivalent:@""];
    hachiItem.target = self;
    hachiItem.state = (active && [theme isEqualToString:kThemeHachiware]) ? NSControlStateValueOn : NSControlStateValueOff;
    [menu addItem:hachiItem];

    NSMenuItem *naiwaItem = [[NSMenuItem alloc] initWithTitle:@"切换为 奶蛙 (Naiwa)"
                                                       action:@selector(onMenuSwitchNaiwa:)
                                                keyEquivalent:@""];
    naiwaItem.target = self;
    naiwaItem.state = (active && [theme isEqualToString:kThemeNaiwa]) ? NSControlStateValueOn : NSControlStateValueOff;
    [menu addItem:naiwaItem];

    NSMenuItem *restoreItem = [[NSMenuItem alloc] initWithTitle:@"恢复 macOS 系统默认指针"
                                                         action:@selector(onRestore:)
                                                  keyEquivalent:@""];
    restoreItem.target = self;
    restoreItem.state = !active ? NSControlStateValueOn : NSControlStateValueOff;
    [menu addItem:restoreItem];

    [menu addItem:[NSMenuItem separatorItem]];

    NSMenuItem *openItem = [[NSMenuItem alloc] initWithTitle:@"打开设置面板…"
                                                      action:@selector(onMenuOpenWindow:)
                                               keyEquivalent:@","];
    openItem.target = self;
    [menu addItem:openItem];

    NSMenuItem *quitItem = [[NSMenuItem alloc] initWithTitle:@"退出指针守护程序"
                                                      action:@selector(onMenuQuit:)
                                               keyEquivalent:@"q"];
    quitItem.target = self;
    [menu addItem:quitItem];

    self.statusItem.menu = menu;
}

- (void)scheduleSilentReapplyWithDelay:(NSTimeInterval)delay {
    if (!isThemeActivePref() || self.isReapplying) return;
    self.isReapplying = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        self.isReapplying = NO;
        if (isThemeActivePref()) {
            reapplyThemeCursorsSilent(savedThemeID(), savedPointSize());
        }
    });
}

- (void)setupSystemMonitors {
    NSNotificationCenter *wsCenter = [[NSWorkspace sharedWorkspace] notificationCenter];
    NSArray<NSNotificationName> *wsEvents = @[
        NSWorkspaceDidWakeNotification,
        NSWorkspaceScreensDidWakeNotification,
        NSWorkspaceSessionDidBecomeActiveNotification
    ];
    for (NSNotificationName ev in wsEvents) {
        [wsCenter addObserverForName:ev object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification *note) {
            (void)note;
            [self scheduleSilentReapplyWithDelay:0.5];
        }];
    }

    NSDistributedNotificationCenter *distCenter = [NSDistributedNotificationCenter defaultCenter];
    [distCenter addObserverForName:@"com.apple.screenIsUnlocked" object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification *note) {
        (void)note;
        [self scheduleSilentReapplyWithDelay:0.5];
    }];
    [distCenter addObserverForName:kShowWindowDistNotif object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification *note) {
        (void)note;
        [self showSettingsWindow];
    }];
    [distCenter addObserverForName:kReloadThemeDistNotif object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification *note) {
        (void)note;
        [self refreshUI];
    }];

    CGDisplayRegisterReconfigurationCallback(handleDisplayReconfig, NULL);

    self.consoleStore = SCDynamicStoreCreate(NULL, CFSTR("com.naiwa.cursor.ConsoleUser"), handleConsoleUserChanged, NULL);
    if (self.consoleStore) {
        CFStringRef key = SCDynamicStoreKeyCreateConsoleUser(NULL);
        if (key) {
            CFArrayRef keys = CFArrayCreate(NULL, (const void **)&key, 1, &kCFTypeArrayCallBacks);
            if (keys) {
                SCDynamicStoreSetNotificationKeys(self.consoleStore, keys, NULL);
                CFRelease(keys);
            }
            CFRelease(key);
        }
        self.consoleRunLoopSource = SCDynamicStoreCreateRunLoopSource(NULL, self.consoleStore, 0);
        if (self.consoleRunLoopSource) {
            CFRunLoopAddSource(CFRunLoopGetMain(), self.consoleRunLoopSource, kCFRunLoopDefaultMode);
        }
    }

    self.watchdogTimer = [NSTimer scheduledTimerWithTimeInterval:3.0
                                                         repeats:YES
                                                           block:^(NSTimer *timer) {
        (void)timer;
        if (!isThemeActivePref()) return;
        CGFloat pt = savedPointSize();
        if (!areThemeCursorsIntact(pt)) {
            NSLog(@"Detected macOS cursor reset (core.13/core.00); silently restoring %@ %.0fpt...", savedThemeID(), pt);
            reapplyThemeCursorsSilent(savedThemeID(), pt);
        }
    }];
    self.watchdogTimer.tolerance = 1.0;
}

- (void)showSettingsWindow {
    [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
    [self refreshUI];
    [self.window makeKeyAndOrderFront:nil];
    [NSApp activateIgnoringOtherApps:YES];
}

- (void)windowWillClose:(NSNotification *)notification {
    (void)notification;
    dispatch_async(dispatch_get_main_queue(), ^{
        [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
    });
}

- (void)onMenuRefresh:(id)sender {
    (void)sender;
    applyThemeCursors(savedThemeID(), savedPointSize(), nil);
    [self refreshUI];
}

- (void)onMenuSwitchHachiware:(id)sender {
    (void)sender;
    setSavedThemeID(kThemeHachiware);
    applyThemeCursors(kThemeHachiware, savedPointSize(), nil);
    [self refreshUI];
}

- (void)onMenuSwitchNaiwa:(id)sender {
    (void)sender;
    setSavedThemeID(kThemeNaiwa);
    applyThemeCursors(kThemeNaiwa, savedPointSize(), nil);
    [self refreshUI];
}

- (void)onMenuOpenWindow:(id)sender {
    (void)sender;
    [self showSettingsWindow];
}

- (void)onMenuQuit:(id)sender {
    (void)sender;
    [NSApp terminate:nil];
}

- (void)refreshUI {
    NSString *theme = savedThemeID();
    NSInteger tIdx = [[self themeOptions] indexOfObject:theme];
    if (tIdx == NSNotFound) tIdx = 0;
    self.themeControl.selectedSegment = tIdx;

    NSString *dir = resolveThemeDir(theme);
    NSString *heroPath = [dir stringByAppendingPathComponent:@"cursor_assets/masters/normal_select.png"];
    self.iconView.image = [[NSImage alloc] initWithContentsOfFile:heroPath];

    NSString *tName = displayNameForTheme(theme);
    self.titleLabel.stringValue = [NSString stringWithFormat:@"%@鼠标指针套装", tName];
    self.applyBtn.title = [NSString stringWithFormat:@"启用%@指针", tName];

    CGFloat pt = savedPointSize();
    NSArray<NSNumber *> *opts = [self sizeOptions];
    NSInteger sIdx = 1;
    double bestDiff = 9999;
    for (NSInteger i = 0; i < (NSInteger)opts.count; i++) {
        double d = fabs(opts[i].doubleValue - pt);
        if (d < bestDiff) { bestDiff = d; sIdx = i; }
    }
    self.sizeControl.selectedSegment = sIdx;

    if (isThemeActivePref()) {
        self.statusLabel.stringValue = [NSString stringWithFormat:@"● 已启用「%@」指针（%.0f pt）", tName, pt];
        self.statusLabel.textColor = [NSColor systemGreenColor];
    } else {
        self.statusLabel.stringValue = @"○ 当前为 macOS 系统默认指针";
        self.statusLabel.textColor = [NSColor secondaryLabelColor];
    }
    self.autoStartCheckbox.state = isAutoStartEnabled() ? NSControlStateValueOn : NSControlStateValueOff;
    [self updateStatusItemIconAndMenu];
}

- (void)themeChanged:(NSSegmentedControl *)sender {
    NSInteger idx = sender.selectedSegment;
    if (idx < 0 || idx >= (NSInteger)[self themeOptions].count) return;
    NSString *theme = [self themeOptions][idx];
    setSavedThemeID(theme);
    applyThemeCursors(theme, savedPointSize(), nil);
    [self refreshUI];
}

- (void)sizeChanged:(NSSegmentedControl *)sender {
    NSInteger idx = sender.selectedSegment;
    if (idx < 0 || idx >= (NSInteger)[self sizeOptions].count) return;
    CGFloat pt = [self sizeOptions][idx].doubleValue;
    setSavedPointSize(pt);
    if (isThemeActivePref()) {
        applyThemeCursors(savedThemeID(), pt, nil);
    }
    [self refreshUI];
}

- (void)onApply:(id)sender {
    (void)sender;
    NSString *err = nil;
    if (!applyThemeCursors(savedThemeID(), savedPointSize(), &err)) {
        NSAlert *alert = [[NSAlert alloc] init];
        alert.messageText = @"启用失败";
        alert.informativeText = err ?: @"未知错误";
        [alert runModal];
    }
    [self refreshUI];
}

- (void)onRestore:(id)sender {
    (void)sender;
    NSString *err = nil;
    if (!restoreDefaultCursors(&err)) {
        NSAlert *alert = [[NSAlert alloc] init];
        alert.messageText = @"恢复失败";
        alert.informativeText = err ?: @"未知错误";
        [alert runModal];
    }
    [self refreshUI];
}

- (void)onToggleAutoStart:(NSButton *)sender {
    setAutoStartEnabled(sender.state == NSControlStateValueOn);
    [self refreshUI];
}

- (void)onOpenOverview:(id)sender {
    (void)sender;
    NSString *dir = resolveThemeDir(savedThemeID());
    NSString *overview = [dir stringByAppendingPathComponent:@"总览.png"];
    if (overview) {
        [[NSWorkspace sharedWorkspace] openURL:[NSURL fileURLWithPath:overview]];
    }
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)sender {
    (void)sender;
    return NO;
}

- (BOOL)applicationShouldHandleReopen:(NSApplication *)sender hasVisibleWindows:(BOOL)flag {
    (void)sender;
    if (!flag) {
        [self showSettingsWindow];
    }
    return YES;
}

@end

// ============================================================================
// Main Entry Point
// ============================================================================

int main(int argc, const char *argv[]) {
    (void)argc; (void)argv;
    @autoreleasepool {
        NSArray<NSString *> *args = [[NSProcessInfo processInfo] arguments];
        BOOL cliMode = NO;
        BOOL menubarMode = NO;
        NSString *action = nil;
        NSString *themeOverride = nil;
        CGFloat sizeOverride = 0;
        NSString *autoStartArg = nil;

        for (NSUInteger i = 1; i < args.count; i++) {
            NSString *a = args[i];
            if ([a isEqualToString:@"--apply"] ||
                [a isEqualToString:@"--apply-if-active"] ||
                [a isEqualToString:@"--restore"] ||
                [a isEqualToString:@"--backup-only"] ||
                [a isEqualToString:@"--status"]) {
                cliMode = YES;
                action = a;
            } else if ([a isEqualToString:@"--menubar"]) {
                menubarMode = YES;
            } else if ([a isEqualToString:@"--theme"] && i + 1 < args.count) {
                themeOverride = args[++i];
            } else if ([a isEqualToString:@"--size"] && i + 1 < args.count) {
                sizeOverride = [args[++i] doubleValue];
            } else if ([a isEqualToString:@"--autostart"] && i + 1 < args.count) {
                cliMode = YES;
                autoStartArg = args[++i];
            }
        }

        if (cliMode) {
            if (autoStartArg) {
                BOOL enable = [autoStartArg isEqualToString:@"on"] || [autoStartArg isEqualToString:@"1"] || [autoStartArg isEqualToString:@"true"];
                BOOL ok = setAutoStartEnabled(enable);
                printf("autostart=%s (%s)\n", enable ? "on" : "off", ok ? "ok" : "failed");
                if (!action) return ok ? 0 : 1;
            }
            if ([action isEqualToString:@"--backup-only"]) {
                BOOL ok = ensureSystemDefaultBackup();
                printf("backup=%s path=%s\n", ok ? "ok" : "failed", systemDefaultBackupPath().UTF8String);
                return ok ? 0 : 1;
            }
            if ([action isEqualToString:@"--apply"]) {
                NSString *theme = themeOverride ?: savedThemeID();
                CGFloat pt = (sizeOverride >= 24 && sizeOverride <= 96) ? sizeOverride : savedPointSize();
                NSString *err = nil;
                BOOL ok = applyThemeCursors(theme, pt, &err);
                if (ok) {
                    [[NSDistributedNotificationCenter defaultCenter] postNotificationName:kReloadThemeDistNotif object:nil];
                    printf("applied=ok theme=%s size=%.0fpt\n", theme.UTF8String, pt);
                    return 0;
                } else {
                    fprintf(stderr, "applied=failed error=%s\n", (err ?: @"unknown").UTF8String);
                    return 1;
                }
            }
            if ([action isEqualToString:@"--apply-if-active"]) {
                if (isThemeActivePref()) {
                    return applyThemeCursors(savedThemeID(), savedPointSize(), nil) ? 0 : 1;
                }
                return 0;
            }
            if ([action isEqualToString:@"--restore"]) {
                NSString *err = nil;
                BOOL ok = restoreDefaultCursors(&err);
                if (ok) {
                    printf("restored=ok\n");
                    return 0;
                } else {
                    fprintf(stderr, "restored=failed error=%s\n", (err ?: @"unknown").UTF8String);
                    return 1;
                }
            }
            if ([action isEqualToString:@"--status"]) {
                loadCursorAPIs();
                CGSConnectionID cid = fn_CGSMainConnectionID ? fn_CGSMainConnectionID() : 0;
                size_t arrowSize = 0, arrowSSize = 0, pointingSize = 0;
                if (cid && fn_CGSGetRegisteredCursorDataSize) {
                    fn_CGSGetRegisteredCursorDataSize(cid, "com.apple.coregraphics.Arrow", &arrowSize);
                    fn_CGSGetRegisteredCursorDataSize(cid, "com.apple.coregraphics.ArrowS", &arrowSSize);
                    fn_CGSGetRegisteredCursorDataSize(cid, "com.apple.cursor.13", &pointingSize);
                }
                printf("active=%s theme=%s size=%.0fpt autostart=%s backup=%s arrowBytes=%zu arrowSBytes=%zu pointingBytes=%zu intact=%s\n",
                       isThemeActivePref() ? "yes" : "no",
                       savedThemeID().UTF8String,
                       savedPointSize(),
                       isAutoStartEnabled() ? "on" : "off",
                       [[NSFileManager defaultManager] fileExistsAtPath:systemDefaultBackupPath()] ? "yes" : "no",
                       arrowSize, arrowSSize, pointingSize,
                       areThemeCursorsIntact(savedPointSize()) ? "yes" : "no");
                return 0;
            }
            return 0;
        }

        pid_t myPID = [[NSProcessInfo processInfo] processIdentifier];
        for (NSRunningApplication *ra in [[NSWorkspace sharedWorkspace] runningApplications]) {
            if (ra.processIdentifier == myPID) continue;
            NSString *execName = ra.executableURL.lastPathComponent;
            if ([execName isEqualToString:@"NaiwaCursor"]) {
                if (!menubarMode) {
                    [[NSDistributedNotificationCenter defaultCenter] postNotificationName:kShowWindowDistNotif object:nil];
                }
                return 0;
            }
        }

        NSApplication *app = [NSApplication sharedApplication];
        [app setActivationPolicy:menubarMode ? NSApplicationActivationPolicyAccessory : NSApplicationActivationPolicyRegular];
        CursorStudioAppDelegate *delegate = [[CursorStudioAppDelegate alloc] init];
        delegate.startInMenubarOnly = menubarMode;
        app.delegate = delegate;
        [app run];
    }
    return 0;
}
