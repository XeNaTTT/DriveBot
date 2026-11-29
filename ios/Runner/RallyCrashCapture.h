#import <Foundation/Foundation.h>

BOOL RREnableCapture(void);
void RRSetSession(NSString * _Nonnull identifier);
NSData * _Nullable RRPendingCrash(void);
NSDictionary<NSString *,NSString *> * _Nonnull RRDecodeCrash(NSData * _Nonnull data);
void RRAcknowledgeCrash(void);
