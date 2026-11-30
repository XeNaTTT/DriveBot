#import "RallyCrashCapture.h"
#import <CrashReporter/CrashReporter.h>

// These functions run at launch or during a normal session transition.
static PLCrashReporter *RRReporter(void) {
    static PLCrashReporter *reporter;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        PLCrashReporterConfig *config = [[PLCrashReporterConfig alloc]
            initWithSignalHandlerType:PLCrashReporterSignalHandlerTypeBSD
            symbolicationStrategy:PLCrashReporterSymbolicationStrategyNone];
        reporter = [[PLCrashReporter alloc] initWithConfiguration:config];
    });
    return reporter;
}
BOOL RREnableCapture(void) { return [RRReporter() enableCrashReporter]; }
void RRSetSession(NSString *identifier) {
    RRReporter().customData = [identifier dataUsingEncoding:NSUTF8StringEncoding];
}
NSData *RRPendingCrash(void) {
    return [RRReporter() hasPendingCrashReport] ? [RRReporter() loadPendingCrashReportData] : nil;
}
NSDictionary *RRDecodeCrash(NSData *data) {
    PLCrashReport *report = [[PLCrashReport alloc] initWithData:data error:nil];
    NSString *text = report ? [PLCrashReportTextFormatter stringValueForCrashReport:report
        withTextFormat:PLCrashReportTextFormatiOS] : nil;
    NSString *session = report.customData ? [[NSString alloc] initWithData:report.customData
        encoding:NSUTF8StringEncoding] : nil;
    return @{@"decoded": report ? @"yes" : @"no", @"session": session ?: @"", @"text": text ?: @"", @"rawBase64": [data base64EncodedStringWithOptions:0]};
}
void RRAcknowledgeCrash(void) { [RRReporter() purgePendingCrashReport]; }
