/*
 * Container app of the Safari extension (/Applications/MIT Token Signing.app). Safari offers
 * the extension once the app is installed; opening the app tells how to turn it on.
 */
#import <Cocoa/Cocoa.h>
#import <SafariServices/SafariServices.h>
#import "HostSession.h"

static void show(BOOL enabled) {
    [NSApp activateIgnoringOtherApps:YES];
    NSAlert *alert = [NSAlert new];
    alert.messageText = enabled ? @"Rozšíření MIT Token Signing je v Safari zapnuté"
                                : @"Zapněte rozšíření MIT Token Signing v Safari";
    alert.informativeText = enabled
        ? @"Pokud stránka rozšíření nenajde, povolte mu ji v Safari → Nastavení → Rozšíření → "
           "MIT Token Signing → Upravit webové stránky."
        : @"V Safari → Nastavení → Rozšíření zaškrtněte MIT Token Signing. Pak u něj v Upravit "
           "webové stránky povolte stránky, na kterých podepisujete.";
    [alert addButtonWithTitle:@"Otevřít nastavení Safari"];
    [alert addButtonWithTitle:@"Zavřít"];
    if ([alert runModal] != NSAlertFirstButtonReturn) {
        [NSApp terminate:nil];
    }
    [SFSafariApplication showPreferencesForExtensionWithIdentifier:MIT_EXTENSION_ID completionHandler:^(NSError *e) {
        dispatch_async(dispatch_get_main_queue(), ^{ [NSApp terminate:nil]; });
    }];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
        [SFSafariExtensionManager getStateOfSafariExtensionWithIdentifier:MIT_EXTENSION_ID
                                                        completionHandler:^(SFSafariExtensionState *state, NSError *e) {
            dispatch_async(dispatch_get_main_queue(), ^{ show(state.enabled); });
        }];
        [NSApp run];
    }
    return 0;
}
