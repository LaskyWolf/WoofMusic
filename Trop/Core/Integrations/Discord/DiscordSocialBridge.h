//
//  DiscordSocialBridge.h
//  Trop
//
//  Created by 686udjie on 24/20/2026.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@protocol DiscordSocialBridgeDelegate <NSObject>
- (void)discordSocialAuthorizationSucceededWithAccessToken:(NSString *)accessToken
                                              refreshToken:(NSString *)refreshToken
                                                expiresIn:(NSInteger)expiresIn
                                                     scope:(NSString *)scope;
- (void)discordSocialAuthorizationFailed:(NSString *)message;
- (void)discordSocialStatusChanged:(NSInteger)status;
@end

/// What the Discord status shows. Times are Unix milliseconds; zero or less means unknown.
@interface DiscordSocialActivity : NSObject
@property(nonatomic, copy) NSString *name;
@property(nonatomic) NSInteger activityType;
@property(nonatomic, copy, nullable) NSString *details;
@property(nonatomic, copy, nullable) NSString *state;
@property(nonatomic) long long startTimeMs;
@property(nonatomic) long long endTimeMs;
@property(nonatomic, copy, nullable) NSString *largeImage;
@property(nonatomic, copy, nullable) NSString *largeText;
@property(nonatomic, copy, nullable) NSString *smallImage;
@property(nonatomic, copy, nullable) NSString *smallText;
/// Each button is a dictionary with "label" and "url".
@property(nonatomic, copy) NSArray<NSDictionary<NSString *, NSString *> *> *buttons;
@end

@interface DiscordSocialBridge : NSObject
+ (instancetype)shared;
@property(nonatomic, weak, nullable) id<DiscordSocialBridgeDelegate> delegate;
- (void)authorize;
- (void)connectWithAccessToken:(NSString *)accessToken;
- (void)sendActivity:(DiscordSocialActivity *)activity NS_SWIFT_NAME(send(_:));
- (void)clearActivity;
- (void)disconnect;
@end

NS_ASSUME_NONNULL_END
