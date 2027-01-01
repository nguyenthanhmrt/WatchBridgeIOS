#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <notify.h>
#import <dlfcn.h>
#import <sys/socket.h>
#import <netinet/in.h>
#import <arpa/inet.h>

// MARK: - Private BulletinBoard & TelephonyUtilities Minimal Declarations (iOS 15.8)

@interface BBAction : NSObject
@property (nonatomic, copy) NSString *identifier;
@property (nonatomic, assign) NSInteger actionType;
@property (nonatomic, assign) NSInteger behavior;
@end

@interface BBResponse : NSObject
@property (nonatomic, copy) NSString *bulletinID;
@property (nonatomic, assign) NSInteger actionType;
@property (nonatomic, copy) NSString *actionID;
@property (nonatomic, copy) NSDictionary *context;
@property (nonatomic, assign) NSInteger actionBehavior;
@end

@interface BBBulletin : NSObject
@property (nonatomic, copy) NSString *sectionID;
@property (nonatomic, copy) NSString *recordID;
@property (nonatomic, copy) NSString *bulletinID;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *subtitle;
@property (nonatomic, copy) NSString *message;
@property (nonatomic, strong) NSDate *date;
- (NSArray<BBAction *> *)supplementaryActions;
- (BBResponse *)responseForAction:(BBAction *)action;
@end

@interface BBServer : NSObject
- (void)publishBulletin:(BBBulletin *)bulletin destinations:(NSUInteger)destinations;
- (void)publishBulletin:(BBBulletin *)bulletin destinations:(NSUInteger)destinations alwaysToLockScreen:(BOOL)always;
- (void)handleResponse:(BBResponse *)response withCompletion:(void (^)(BOOL))completion;
@end

@interface TUHandle : NSObject
@property (nonatomic, copy, readonly) NSString *value;
@end

@interface TUCallProvider : NSObject
@property (nonatomic, copy, readonly) NSString *localizedName;
@end

@interface TUCall : NSObject
@property (nonatomic, copy, readonly) NSString *callUUID;
@property (nonatomic, copy, readonly) NSString *displayName;
@property (nonatomic, strong, readonly) TUHandle *handle;
@property (nonatomic, strong, readonly) TUCallProvider *provider;
@property (nonatomic, assign, readonly) BOOL isVideo;
@property (nonatomic, assign, readonly) BOOL isOutgoing;
@property (nonatomic, assign, readonly) int status; // 4 = incoming ringing, 6 = disconnected
@end

@interface TUCallCenter : NSObject
+ (instancetype)sharedInstance;
- (NSArray<TUCall *> *)currentCalls;
- (void)answerCall:(TUCall *)call;
- (void)disconnectCall:(TUCall *)call;
@end

// MARK: - Bridge State & Socket Client (127.0.0.1:49265)

static NSString *const kWBDarwinNotifyBulletin = @"com.watchbridge.ios15.bulletin";
static NSString *const kWBDarwinNotifyReply = @"com.watchbridge.ios15.reply";
static NSString *const kWBQueueDir = @"/var/mobile/Library/Caches/WatchBridge";
static NSString *const kWBInboundQueue = @"/var/mobile/Library/Caches/WatchBridge/inbound_queue.ndjson";
static NSString *const kWBOutboundReply = @"/var/mobile/Library/Caches/WatchBridge/outbound_reply.json";
static const uint16_t kWBBridgePort = 49265;

static __weak BBServer *gSharedBBServer = nil;
static NSMutableDictionary<NSString *, BBBulletin *> *gRecentBulletins = nil;
static dispatch_queue_t gBridgeQueue = nil;
static int gClientSock = -1;

typedef Boolean (*MRMediaRemoteSendCommandFunc)(uint32_t command, CFDictionaryRef options);
typedef void (*MRMediaRemoteGetNowPlayingInfoFunc)(dispatch_queue_t queue, void (^completion)(CFDictionaryRef info));
static MRMediaRemoteSendCommandFunc gMRSendCommand = NULL;
static MRMediaRemoteGetNowPlayingInfoFunc gMRGetNowPlaying = NULL;

static void WBConnectSocketIfNeeded(void);
static void WBHandleOutboundCommandData(NSData *jsonData);

static void WBLoadMediaRemoteSymbols(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        void *handle = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY);
        if (handle) {
            gMRSendCommand = (MRMediaRemoteSendCommandFunc)dlsym(handle, "MRMediaRemoteSendCommand");
            gMRGetNowPlaying = (MRMediaRemoteGetNowPlayingInfoFunc)dlsym(handle, "MRMediaRemoteGetNowPlayingInfo");
        }
    });
}

static NSString *WBFriendlyAppName(NSString *bundleID) {
    if (!bundleID) return @"Thông báo";
    if ([bundleID isEqualToString:@"vn.com.vng.zingalo"]) return @"Zalo";
    if ([bundleID isEqualToString:@"vn.com.vng.zalopay"]) return @"ZaloPay";
    if ([bundleID isEqualToString:@"com.facebook.Messenger"]) return @"Messenger";
    if ([bundleID isEqualToString:@"com.apple.MobileSMS"]) return @"Tin nhắn";
    if ([bundleID isEqualToString:@"com.apple.mobilephone"]) return @"Điện thoại";
    if ([bundleID isEqualToString:@"ph.telegra.Telegraph"]) return @"Telegram";
    if ([bundleID isEqualToString:@"net.whatsapp.WhatsApp"]) return @"WhatsApp";
    return bundleID.pathExtension.length > 0 ? bundleID.pathExtension : bundleID;
}

static void WBWriteFallbackQueue(NSData *ndjsonLine) {
    @try {
        NSFileManager *fm = [NSFileManager defaultManager];
        if (![fm fileExistsAtPath:kWBQueueDir]) {
            [fm createDirectoryAtPath:kWBQueueDir withIntermediateDirectories:YES attributes:nil error:nil];
        }
        if (![fm fileExistsAtPath:kWBInboundQueue]) {
            [ndjsonLine writeToFile:kWBInboundQueue atomically:YES];
        } else {
            NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:kWBInboundQueue];
            [fh seekToEndOfFile];
            [fh writeData:ndjsonLine];
            [fh closeFile];
        }
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(),
            (__bridge CFStringRef)kWBDarwinNotifyBulletin,
            NULL,
            NULL,
            true
        );
    } @catch (NSException *ex) {}
}

static void WBSendEventDictionary(NSDictionary *dict) {
    if (!gBridgeQueue) return;
    dispatch_async(gBridgeQueue, ^{
        @try {
            NSError *err = nil;
            NSData *raw = [NSJSONSerialization dataWithJSONObject:dict options:0 error:&err];
            if (!raw || err) return;

            NSMutableData *line = [raw mutableCopy];
            uint8_t nl = '\n';
            [line appendBytes:&nl length:1];

            WBConnectSocketIfNeeded();
            if (gClientSock >= 0) {
                ssize_t sent = send(gClientSock, line.bytes, line.length, 0);
                if (sent <= 0) {
                    close(gClientSock);
                    gClientSock = -1;
                    WBWriteFallbackQueue(line);
                }
            } else {
                WBWriteFallbackQueue(line);
            }
        } @catch (NSException *ex) {}
    });
}

static void WBStartSocketReadLoop(int sock) {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        NSMutableData *buffer = [NSMutableData data];
        uint8_t chunk[2048];
        while (sock == gClientSock && sock >= 0) {
            ssize_t n = recv(sock, chunk, sizeof(chunk), 0);
            if (n <= 0) {
                close(sock);
                if (gClientSock == sock) gClientSock = -1;
                break;
            }
            [buffer appendBytes:chunk length:n];
            while (YES) {
                NSRange nlRange = [buffer rangeOfData:[NSData dataWithBytes:"\n" length:1]
                                              options:0
                                                range:NSMakeRange(0, buffer.length)];
                if (nlRange.location == NSNotFound) break;
                NSData *line = [buffer subdataWithRange:NSMakeRange(0, nlRange.location)];
                [buffer replaceBytesInRange:NSMakeRange(0, nlRange.location + 1) withBytes:NULL length:0];
                if (line.length > 0) {
                    WBHandleOutboundCommandData(line);
                }
            }
        }
    });
}

static void WBConnectSocketIfNeeded(void) {
    if (gClientSock >= 0) return;
    int sock = socket(AF_INET, SOCK_STREAM, 0);
    if (sock < 0) return;

    int yes = 1;
    setsockopt(sock, SOL_SOCKET, SO_NOSIGPIPE, &yes, sizeof(yes));

    struct timeval tv;
    tv.tv_sec = 1;
    tv.tv_usec = 0;
    setsockopt(sock, SOL_SOCKET, SO_SNDTIMEO, &tv, sizeof(tv));

    struct sockaddr_in addr;
    memset(&addr, 0, sizeof(addr));
    addr.sin_family = AF_INET;
    addr.sin_port = htons(kWBBridgePort);
    inet_pton(AF_INET, "127.0.0.1", &addr.sin_addr);

    if (connect(sock, (struct sockaddr *)&addr, sizeof(addr)) == 0) {
        gClientSock = sock;
        WBStartSocketReadLoop(sock);
    } else {
        close(sock);
    }
}

// MARK: - Execute Quick Reply / Call Action / Media Command from Apple Watch

static void WBExecuteQuickReply(NSString *recordID, NSString *replyText) {
    if (!recordID || !replyText.length || !gSharedBBServer) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        @try {
            BBBulletin *bulletin = gRecentBulletins[recordID];
            if (!bulletin) return;

            BBAction *replyAction = nil;
            if ([bulletin respondsToSelector:@selector(supplementaryActions)]) {
                for (BBAction *action in [bulletin supplementaryActions]) {
                    if (action.behavior == 1 || [[action.identifier lowercaseString] containsString:@"reply"]) {
                        replyAction = action;
                        break;
                    }
                }
            }

            if (replyAction && [bulletin respondsToSelector:@selector(responseForAction:)]) {
                BBResponse *resp = [bulletin responseForAction:replyAction];
                if (resp) {
                    NSMutableDictionary *ctx = [resp.context mutableCopy] ?: [NSMutableDictionary dictionary];
                    ctx[@"UIUserNotificationActionResponseTypedTextKey"] = replyText;
                    ctx[@"userResponse"] = replyText;
                    resp.context = ctx;
                    [gSharedBBServer handleResponse:resp withCompletion:^(BOOL success) {}];
                }
            }
        } @catch (NSException *ex) {}
    });
}

static void WBExecuteCallAction(NSString *action) {
    dispatch_async(dispatch_get_main_queue(), ^{
        @try {
            Class ccClass = NSClassFromString(@"TUCallCenter");
            if (!ccClass) return;
            TUCallCenter *center = [ccClass sharedInstance];
            TUCall *incoming = nil;
            for (TUCall *call in [center currentCalls]) {
                if (!call.isOutgoing) {
                    incoming = call;
                    break;
                }
            }
            if (!incoming) return;
            if ([action isEqualToString:@"accept"]) {
                [center answerCall:incoming];
            } else if ([action isEqualToString:@"decline"] || [action isEqualToString:@"busyReply"]) {
                [center disconnectCall:incoming];
            }
        } @catch (NSException *ex) {}
    });
}

static void WBExecuteMediaCommand(NSString *action) {
    WBLoadMediaRemoteSymbols();
    if (!gMRSendCommand) return;
    if ([action isEqualToString:@"playPause"]) {
        gMRSendCommand(2, NULL);
    } else if ([action isEqualToString:@"nextTrack"]) {
        gMRSendCommand(4, NULL);
    } else if ([action isEqualToString:@"previousTrack"]) {
        gMRSendCommand(5, NULL);
    }
}

static void WBHandleOutboundCommandData(NSData *jsonData) {
    @try {
        NSDictionary *cmd = [NSJSONSerialization JSONObjectWithData:jsonData options:0 error:nil];
        if (![cmd isKindOfClass:[NSDictionary class]]) return;
        NSString *type = cmd[@"command"];
        if ([type isEqualToString:@"quickReply"]) {
            WBExecuteQuickReply(cmd[@"recordID"], cmd[@"text"]);
        } else if ([type isEqualToString:@"callAction"]) {
            WBExecuteCallAction(cmd[@"action"]);
        } else if ([type isEqualToString:@"mediaCommand"]) {
            WBExecuteMediaCommand(cmd[@"action"]);
        }
    } @catch (NSException *ex) {}
}

static void WBDarwinReplyCallback(CFNotificationCenterRef center, void *observer, CFStringRef name, const void *object, CFDictionaryRef userInfo) {
    NSData *data = [NSData dataWithContentsOfFile:kWBOutboundReply];
    if (data.length > 0) {
        WBHandleOutboundCommandData(data);
    }
}

static void WBForwardBulletin(BBServer *server, BBBulletin *bulletin) {
    if (!bulletin || !bulletin.sectionID) return;
    gSharedBBServer = server;

    NSString *recID = bulletin.recordID ?: (bulletin.bulletinID ?: [[NSUUID UUID] UUIDString]);
    if (gRecentBulletins) {
        gRecentBulletins[recID] = bulletin;
        if (gRecentBulletins.count > 50) {
            [gRecentBulletins removeAllObjects];
            gRecentBulletins[recID] = bulletin;
        }
    }

    NSString *bundleID = bulletin.sectionID ?: @"unknown";
    NSString *title = bulletin.title ?: WBFriendlyAppName(bundleID);
    NSString *subtitle = bulletin.subtitle ?: @"";
    NSString *body = bulletin.message ?: @"";

    BOOL canReply = NO;
    if ([bulletin respondsToSelector:@selector(supplementaryActions)]) {
        for (BBAction *action in [bulletin supplementaryActions]) {
            if (action.behavior == 1 || [[action.identifier lowercaseString] containsString:@"reply"]) {
                canReply = YES;
                break;
            }
        }
    }

    NSDictionary *payload = @{
        @"event": @"bulletin",
        @"recordID": recID,
        @"bundleID": bundleID,
        @"appName": WBFriendlyAppName(bundleID),
        @"title": title,
        @"subtitle": subtitle,
        @"body": body,
        @"canQuickReply": @(canReply),
        @"timestamp": @([[NSDate date] timeIntervalSince1970])
    };
    WBSendEventDictionary(payload);
}

// MARK: - Logos Hooks

%hook BBServer

- (void)publishBulletin:(BBBulletin *)bulletin destinations:(NSUInteger)destinations alwaysToLockScreen:(BOOL)always {
    %orig;
    WBForwardBulletin(self, bulletin);
}

- (void)publishBulletin:(BBBulletin *)bulletin destinations:(NSUInteger)destinations {
    %orig;
    WBForwardBulletin(self, bulletin);
}

%end

%hook TUCallCenter

- (void)handleCallStatusChanged:(TUCall *)call {
    %orig;
    @try {
        if (!call) return;
        NSString *caller = call.displayName ?: (call.handle.value ?: @"Cuộc gọi đến");
        NSString *provider = call.provider.localizedName ?: @"Điện thoại";
        if (call.status == 4 && !call.isOutgoing) {
            WBSendEventDictionary(@{
                @"event": @"call",
                @"recordID": call.callUUID ?: [[NSUUID UUID] UUIDString],
                @"appName": provider,
                @"title": caller,
                @"subtitle": call.handle.value ?: @"",
                @"isVideo": @(call.isVideo),
                @"timestamp": @([[NSDate date] timeIntervalSince1970])
            });
        } else if (call.status == 6) {
            WBSendEventDictionary(@{
                @"event": @"callEnded",
                @"recordID": call.callUUID ?: @"",
                @"appName": provider,
                @"title": caller
            });
        }
    } @catch (NSException *ex) {}
}

%end

%ctor {
    @autoreleasepool {
        gBridgeQueue = dispatch_queue_create("com.watchbridge.tweak.queue", DISPATCH_QUEUE_SERIAL);
        gRecentBulletins = [NSMutableDictionary dictionary];
        WBLoadMediaRemoteSymbols();

        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDarwinNotifyCenter(),
            NULL,
            WBDarwinReplyCallback,
            (__bridge CFStringRef)kWBDarwinNotifyReply,
            NULL,
            CFNotificationSuspensionBehaviorDeliverImmediately
        );

        // Observe system-wide Now Playing updates via MediaRemote
        [[NSNotificationCenter defaultCenter] addObserverForName:@"kMRMediaRemoteNowPlayingInfoDidChangeNotification"
                                                          object:nil
                                                           queue:[NSOperationQueue mainQueue]
                                                      usingBlock:^(NSNotification *note) {
            if (!gMRGetNowPlaying) return;
            gMRGetNowPlaying(gBridgeQueue, ^(CFDictionaryRef info) {
                if (!info) return;
                NSDictionary *dict = (__bridge NSDictionary *)info;
                NSString *title = dict[@"kMRMediaRemoteNowPlayingInfoTitle"] ?: @"Đang phát";
                NSString *artist = dict[@"kMRMediaRemoteNowPlayingInfoArtist"] ?: @"iPhone";
                NSNumber *rate = dict[@"kMRMediaRemoteNowPlayingInfoPlaybackRate"];
                WBSendEventDictionary(@{
                    @"event": @"media",
                    @"title": title,
                    @"artist": artist,
                    @"isPlaying": @(rate.doubleValue > 0.0),
                    @"appName": @"MediaRemote"
                });
            });
        }];
    }
}
