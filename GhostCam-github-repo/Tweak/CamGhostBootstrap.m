//
//  CamGhostBootstrap.m
//  CamGhost
//
//  Chỉ 1 việc: dylib vừa được load thì gọi sang Swift.
//  Dời 0.4s cho app load xong UIKit/AVFoundation rồi mới swizzle.
//

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

extern void CamGhostStart(void);

__attribute__((constructor))
static void camghost_bootstrap(void) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        CamGhostStart();
    });
}
