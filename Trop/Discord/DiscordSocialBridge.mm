//
//  DiscordSocialBridge.mm
//  Trop
//
//  Created by 686udjie on 24/20/2026.
//

#if __has_include(<discordpp.h>)

#define DISCORDPP_IMPLEMENTATION
#include <discordpp.h>

#import "DiscordSocialBridge.h"

#include <memory>
#include <string>

using discordpp::Client;

static NSString *DiscordString(const std::string &value) {
    return [NSString stringWithUTF8String:value.c_str()] ?: @"";
}

/// The SDK's activity type for the number Swift sends. Unknown numbers mean Playing.
static discordpp::ActivityTypes DiscordActivityType(NSInteger activityType) {
    switch (activityType) {
        case 1: return discordpp::ActivityTypes::Streaming;
        case 2: return discordpp::ActivityTypes::Listening;
        case 3: return discordpp::ActivityTypes::Watching;
        case 4: return discordpp::ActivityTypes::CustomStatus;
        case 5: return discordpp::ActivityTypes::Competing;
        default: return discordpp::ActivityTypes::Playing;
    }
}

/// Adds the images and their texts. Without any image the activity gets no assets.
static void SetDiscordAssets(discordpp::Activity &activity, NSString *largeImage, NSString *largeText,
                             NSString *smallImage, NSString *smallText) {
    if (!largeImage.length && !smallImage.length) return;
    discordpp::ActivityAssets assets;
    if (largeImage.length) assets.SetLargeImage(largeImage.UTF8String);
    if (largeText.length) assets.SetLargeText(largeText.UTF8String);
    if (smallImage.length) assets.SetSmallImage(smallImage.UTF8String);
    if (smallText.length) assets.SetSmallText(smallText.UTF8String);
    activity.SetAssets(assets);
}

/// Adds every button that has both a label and a URL.
static void AddDiscordButtons(discordpp::Activity &activity, NSArray<NSDictionary<NSString *, NSString *> *> *buttons) {
    for (NSDictionary<NSString *, NSString *> *buttonData in buttons) {
        NSString *label = buttonData[@"label"];
        NSString *url = buttonData[@"url"];
        if (!label.length || !url.length) continue;
        discordpp::ActivityButton button;
        button.SetLabel(label.UTF8String);
        button.SetUrl(url.UTF8String);
        activity.AddButton(std::move(button));
    }
}

/// Adds the start and end times. Zero or less means that time is unknown.
static void SetDiscordTimestamps(discordpp::Activity &activity, long long startTimeMs, long long endTimeMs) {
    if (startTimeMs <= 0 && endTimeMs <= 0) return;
    discordpp::ActivityTimestamps timestamps;
    if (startTimeMs > 0) timestamps.SetStart(static_cast<uint64_t>(startTimeMs));
    if (endTimeMs > 0) timestamps.SetEnd(static_cast<uint64_t>(endTimeMs));
    activity.SetTimestamps(timestamps);
}

@interface DiscordSocialBridge () {
    std::unique_ptr<Client> _client;
    std::optional<discordpp::AuthorizationCodeVerifier> _verifier;
    NSTimer *_callbackTimer;
    NSTimer *_authorizationTimeoutTimer;
    BOOL _authorizing;
}
- (void)startCallbackPump;
- (void)stopCallbackPump;
- (void)pumpCallbacks;
- (void)authorizationTimedOut;
- (void)exchangeCode:(const std::string &)code redirectUri:(const std::string &)redirectUri;
- (void)useAccessToken:(const std::string &)accessToken
          refreshToken:(const std::string &)refreshToken
             expiresIn:(int32_t)expiresIn
                scopes:(const std::string &)scopes;
- (void)startAuthorizationTimeout;
@end

@implementation DiscordSocialBridge

+ (instancetype)shared {
    static DiscordSocialBridge *bridge;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ bridge = [DiscordSocialBridge new]; });
    return bridge;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _client = std::make_unique<Client>();
        _client->SetApplicationId(1563918327238107187ULL);
        _client->SetStatusChangedCallback([weakSelf = self](Client::Status status,
                                                              Client::Error,
                                                              int32_t errorDetail) {
            dispatch_async(dispatch_get_main_queue(), ^{
                DiscordSocialBridge *strongSelf = weakSelf;
                if (!strongSelf) return;
                NSLog(@"[DiscordSocialSDK] status=%d errorDetail=%d", (int)status, errorDetail);
                // Nothing left to pump once the client is idle.
                if (status == Client::Status::Disconnected && !strongSelf->_authorizing) {
                    [strongSelf stopCallbackPump];
                }
                [strongSelf.delegate discordSocialStatusChanged:(NSInteger)status];
            });
        });
    }
    return self;
}

/// The SDK only delivers callbacks while `RunCallbacks` is pumped, so the
/// timer runs from authorize/connect until the client is disconnected.
- (void)startCallbackPump {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self->_callbackTimer) return;
        self->_callbackTimer = [NSTimer scheduledTimerWithTimeInterval:0.05
                                                                  target:self
                                                                selector:@selector(pumpCallbacks)
                                                                userInfo:nil
                                                                 repeats:YES];
        NSLog(@"[DiscordSocialSDK] callback pump started");
    });
}

- (void)stopCallbackPump {
    [_callbackTimer invalidate];
    _callbackTimer = nil;
    NSLog(@"[DiscordSocialSDK] callback pump stopped");
}

- (void)authorize {
    if (!_client) return;
    _authorizing = YES;
    [self startCallbackPump];

    _verifier = _client->CreateAuthorizationCodeVerifier();
    if (!_verifier || !_verifier->Challenge()) {
        [self fail:"Discord SDK could not create a PKCE verifier"];
        return;
    }
    discordpp::AuthorizationArgs args;
    args.SetClientId(1563918327238107187ULL);
    args.SetScopes(Client::GetDefaultPresenceScopes());
    args.SetCodeChallenge(_verifier->Challenge());
    args.SetCustomSchemeParam("discord-1563918327238107187");

    NSLog(@"[DiscordSocialSDK] authorize scopes=%s redirect=discord-1563918327238107187:/authorize/callback",
          args.Scopes().c_str());
    _client->Authorize(std::move(args), [weakSelf = self](discordpp::ClientResult result,
                                                          std::string code,
                                                          std::string redirectUri) {
        DiscordSocialBridge *strongSelf = weakSelf;
        if (!strongSelf) return;
        if (!result.Successful() || code.empty()) {
            [strongSelf fail:result.ToString()];
            return;
        }
        [strongSelf exchangeCode:code redirectUri:redirectUri];
    });
    NSLog(@"[DiscordSocialSDK] authorize request submitted");
    [self startAuthorizationTimeout];
}

/// Trades the code from Discord for a token.
- (void)exchangeCode:(const std::string &)code redirectUri:(const std::string &)redirectUri {
    NSLog(@"[DiscordSocialSDK] authorize returned code redirect=%s", redirectUri.c_str());
    _client->GetToken(1563918327238107187ULL,
                      code,
                      _verifier->Verifier(),
                      redirectUri,
                      [weakSelf = self](discordpp::ClientResult tokenResult,
                                        std::string accessToken,
                                        std::string refreshToken,
                                        discordpp::AuthorizationTokenType,
                                        int32_t expiresIn,
                                        std::string scopes) {
        DiscordSocialBridge *self = weakSelf;
        if (!self) return;
        if (!tokenResult.Successful() || accessToken.empty()) {
            [self fail:tokenResult.ToString()];
            return;
        }
        NSLog(@"[DiscordSocialSDK] token exchange succeeded expiresIn=%d", expiresIn);
        [self useAccessToken:accessToken refreshToken:refreshToken expiresIn:expiresIn scopes:scopes];
    });
}

/// Gives the new token to the client, then tells the delegate and connects.
- (void)useAccessToken:(const std::string &)accessToken
          refreshToken:(const std::string &)refreshToken
             expiresIn:(int32_t)expiresIn
                scopes:(const std::string &)scopes {
    _client->UpdateToken(discordpp::AuthorizationTokenType::Bearer,
                         accessToken,
                         [self, accessToken, refreshToken, expiresIn, scopes](discordpp::ClientResult updateResult) {
        if (!updateResult.Successful()) {
            [self fail:updateResult.ToString()];
            return;
        }
        [self->_authorizationTimeoutTimer invalidate];
        self->_authorizationTimeoutTimer = nil;
        self->_authorizing = NO;
        dispatch_async(dispatch_get_main_queue(), ^{
            [self.delegate discordSocialAuthorizationSucceededWithAccessToken:DiscordString(accessToken)
                                                                   refreshToken:DiscordString(refreshToken)
                                                                     expiresIn:expiresIn
                                                                          scope:DiscordString(scopes)];
        });
        self->_client->Connect();
    });
}

/// Fails the login if Discord does not call back within 60 seconds.
- (void)startAuthorizationTimeout {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self->_authorizationTimeoutTimer invalidate];
        self->_authorizationTimeoutTimer = [NSTimer scheduledTimerWithTimeInterval:60.0
                                                                            target:self
                                                                          selector:@selector(authorizationTimedOut)
                                                                          userInfo:nil
                                                                           repeats:NO];
    });
}

- (void)pumpCallbacks {
    discordpp::RunCallbacks();
}

- (void)authorizationTimedOut {
    NSLog(@"[DiscordSocialSDK] authorization timed out waiting for callback");
    [self fail:"Discord authorization timed out. Check Discord installation and the callback URL scheme."];
}

- (void)connectWithAccessToken:(NSString *)accessToken {
    if (!_client || accessToken.length == 0) return;
    [self startCallbackPump];
    std::string token = accessToken.UTF8String ?: "";
    _client->UpdateToken(discordpp::AuthorizationTokenType::Bearer, token,
                         [weakSelf = self](discordpp::ClientResult result) {
        DiscordSocialBridge *self = weakSelf;
        if (!self) return;
        if (!result.Successful()) {
            [self fail:result.ToString()];
            return;
        }
        NSLog(@"[DiscordSocialSDK] stored token accepted; connecting");
        self->_client->Connect();
    });
}

- (void)updateActivityWithName:(NSString *)name
                 activityType:(NSInteger)activityType
                       details:(NSString *)details
                          state:(NSString *)state
                    startTimeMs:(long long)startTimeMs
                      endTimeMs:(long long)endTimeMs
                    largeImage:(NSString *)largeImage
                     largeText:(NSString *)largeText
                    smallImage:(NSString *)smallImage
                     smallText:(NSString *)smallText
                       buttons:(NSArray<NSDictionary<NSString *, NSString *> *> *)buttons {
    if (!_client) return;
    discordpp::Activity activity;
    activity.SetType(DiscordActivityType(activityType));
    NSLog(@"[DiscordSocialSDK] sending activity type=%ld", (long)activityType);
    activity.SetName(name.UTF8String ?: "Trop");
    if (details.length) activity.SetDetails(details.UTF8String);
    if (state.length) activity.SetState(state.UTF8String);
    SetDiscordAssets(activity, largeImage, largeText, smallImage, smallText);
    AddDiscordButtons(activity, buttons);
    SetDiscordTimestamps(activity, startTimeMs, endTimeMs);
    _client->UpdateRichPresence(std::move(activity), [](discordpp::ClientResult result) {
        if (!result.Successful()) NSLog(@"[DiscordSocialSDK] presence failed: %@", DiscordString(result.ToString()));
    });
}

- (void)clearActivity {
    if (!_client) return;
    _client->UpdateRichPresence(discordpp::Activity{}, [](discordpp::ClientResult) {});
}

- (void)disconnect {
    if (_client) _client->Disconnect();
}

- (void)fail:(const std::string &)message {
    [_authorizationTimeoutTimer invalidate];
    _authorizationTimeoutTimer = nil;
    _authorizing = NO;
    if (_client && _client->GetStatus() == Client::Status::Disconnected) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self stopCallbackPump]; });
    }
    NSString *value = DiscordString(message);
    NSLog(@"[DiscordSocialSDK] error=%@", value);
    dispatch_async(dispatch_get_main_queue(), ^{
        [self.delegate discordSocialAuthorizationFailed:value];
    });
}

@end

#else

// The Discord Social SDK is a proprietary binary that is not in this repository
// (see README, "Discord Social SDK"). Without it Discord login reports an error.
#import "DiscordSocialBridge.h"

@implementation DiscordSocialBridge

+ (instancetype)shared {
    static DiscordSocialBridge *bridge;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ bridge = [DiscordSocialBridge new]; });
    return bridge;
}

- (void)authorize {
    [self.delegate discordSocialAuthorizationFailed:@"Discord Social SDK is not bundled in this build."];
}

- (void)connectWithAccessToken:(NSString *)accessToken {}

- (void)updateActivityWithName:(NSString *)name
                 activityType:(NSInteger)activityType
                       details:(NSString *)details
                          state:(NSString *)state
                    startTimeMs:(long long)startTimeMs
                      endTimeMs:(long long)endTimeMs
                    largeImage:(NSString *)largeImage
                     largeText:(NSString *)largeText
                    smallImage:(NSString *)smallImage
                     smallText:(NSString *)smallText
                       buttons:(NSArray<NSDictionary<NSString *, NSString *> *> *)buttons {}

- (void)clearActivity {}

- (void)disconnect {}

@end

#endif
