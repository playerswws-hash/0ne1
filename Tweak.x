#import <UIKit/UIKit.h>
#import <ImageIO/ImageIO.h>
#import <objc/runtime.h>

// ---- config (uncalibrated values are marked) ----
#define AT_DIR        @"/var/jb/Library/AniTime"   // files: 0.gif ... 9.gif, colon.gif (names inferred from the old binary, verify with ls)
#define AT_MIN_POINT  40.0                          // UNCALIBRATED: labels with a smaller font (status bar clock) are ignored
#define AT_MAX_FRAMES 300

static const void *kOverlayKey = &kOverlayKey;
static NSMutableDictionary<NSString *, UIImage *> *gCache;
static NSRegularExpression *gClockRE;

static UIImage *ATImage(NSString *name) {
    UIImage *cached = gCache[name];
    if (cached) return cached;
    NSString *path = [NSString stringWithFormat:@"%@/%@.gif", AT_DIR, name];
    NSData *data = [NSData dataWithContentsOfFile:path];
    if (data.length == 0) return nil;
    CGImageSourceRef src = CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL);
    if (!src) return nil;
    size_t count = CGImageSourceGetCount(src);
    if (count == 0 || count > AT_MAX_FRAMES) { CFRelease(src); return nil; }
    NSMutableArray<UIImage *> *frames = [NSMutableArray arrayWithCapacity:count];
    double total = 0;
    for (size_t i = 0; i < count; i++) {
        CGImageRef cg = CGImageSourceCreateImageAtIndex(src, i, NULL);
        if (!cg) continue;
        [frames addObject:[UIImage imageWithCGImage:cg]];
        CGImageRelease(cg);
        NSDictionary *props = CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(src, i, NULL));
        NSDictionary *gif = props[(NSString *)kCGImagePropertyGIFDictionary];
        double d = [gif[(NSString *)kCGImagePropertyGIFUnclampedDelayTime] doubleValue];
        if (d <= 0.011) d = [gif[(NSString *)kCGImagePropertyGIFDelayTime] doubleValue];
        if (d <= 0.011) d = 0.1;
        total += d;
    }
    CFRelease(src);
    if (frames.count == 0) return nil;
    UIImage *img = frames.count == 1 ? frames[0] : [UIImage animatedImageWithImages:frames duration:total];
    if (img.size.width <= 0 || img.size.height <= 0) return nil;
    gCache[name] = img;
    return img;
}

static NSString *ATClockText(UILabel *l) {
    NSString *s = l.text ?: l.attributedText.string;
    NSUInteger n = s.length;
    if (n < 4 || n > 5) return nil;
    if (l.font.pointSize < AT_MIN_POINT) return nil;
    if ([gClockRE numberOfMatchesInString:s options:0 range:NSMakeRange(0, n)] != 1) return nil;
    return s;
}

static NSString *ATName(unichar c) { return c == ':' ? @"colon" : [NSString stringWithFormat:@"%C", c]; }

static BOOL ATIsEffectView(UIView *v) {
    NSString *n = NSStringFromClass(v.class);
    return [n containsString:@"Vibrancy"] || [n containsString:@"Effect"] ||
           [n containsString:@"Material"] || [n containsString:@"Backdrop"];
}

// First ancestor that is not a vibrancy/material container, so the overlay is not recoloured.
static UIView *ATHost(UILabel *l) {
    UIView *h = l.superview;
    while (h && ATIsEffectView(h)) h = h.superview;
    return h;
}

static void ATRemove(UILabel *l) {
    UIView *o = objc_getAssociatedObject(l, kOverlayKey);
    if (!o) return;
    [o removeFromSuperview];
    objc_setAssociatedObject(l, kOverlayKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    l.alpha = 1.0;
}

static void ATUpdate(UILabel *l) {
    NSString *s = ATClockText(l);
    if (!s) { ATRemove(l); return; }

    CGFloat H = l.bounds.size.height;
    UIView *host = ATHost(l);
    if (H <= 0 || !host) return;

    // All images must exist, otherwise the stock clock stays untouched.
    NSMutableArray<UIImage *> *imgs = [NSMutableArray arrayWithCapacity:s.length];
    CGFloat total = 0;
    for (NSUInteger i = 0; i < s.length; i++) {
        UIImage *img = ATImage(ATName([s characterAtIndex:i]));
        if (!img) { ATRemove(l); return; }
        [imgs addObject:img];
        total += H * img.size.width / img.size.height;
    }

    UIView *box = objc_getAssociatedObject(l, kOverlayKey);
    if (!box) {
        box = [UIView new];
        box.userInteractionEnabled = NO;
        objc_setAssociatedObject(l, kOverlayKey, box, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (box.superview != host) [host addSubview:box];
    box.layer.compositingFilter = nil;
    box.layer.filters = nil;

    if (![box.accessibilityIdentifier isEqualToString:s]) {
        for (UIView *v in [box.subviews copy]) [v removeFromSuperview];
        for (UIImage *img in imgs) {
            UIImageView *iv = [[UIImageView alloc] initWithImage:img];
            iv.contentMode = UIViewContentModeScaleAspectFit;
            iv.userInteractionEnabled = NO;
            [box addSubview:iv];
        }
        box.accessibilityIdentifier = s;
    }

    CGRect r = [host convertRect:l.bounds fromView:l];
    box.frame = CGRectMake(CGRectGetMidX(r) - total / 2.0, r.origin.y, total, H);
    CGFloat x = 0;
    for (NSUInteger i = 0; i < box.subviews.count && i < imgs.count; i++) {
        CGFloat w = H * imgs[i].size.width / imgs[i].size.height;
        box.subviews[i].frame = CGRectMake(x, 0, w, H);
        x += w;
    }
    if (l.alpha != 0.0) l.alpha = 0.0;
}

%hook UILabel
- (void)setText:(NSString *)t { %orig; ATUpdate(self); }
- (void)setAttributedText:(NSAttributedString *)t { %orig; ATUpdate(self); }
- (void)layoutSubviews { %orig; ATUpdate(self); }
%end

%ctor {
    gCache = [NSMutableDictionary new];
    gClockRE = [NSRegularExpression regularExpressionWithPattern:@"^[0-9]{1,2}:[0-9]{2}$" options:0 error:nil];
}
