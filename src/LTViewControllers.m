#import "LTViewControllers.h"
#import "LTSpotifyClient.h"
#import "LTDoHResolver.h"
#import <AVFoundation/AVFoundation.h>

static UIColor *LTBackground(void) { return [UIColor colorWithRed:0.07 green:0.07 blue:0.08 alpha:1.0]; }
static UIColor *LTAccent(void) { return [UIColor colorWithRed:0.12 green:0.84 blue:0.38 alpha:1.0]; }

void LTStyleTable(UITableView *table) {
    table.backgroundColor = LTBackground();
    table.separatorColor = [UIColor colorWithWhite:0.22 alpha:1.0];
}
void LTShowMessage(UIViewController *vc, NSString *title, NSString *message) {
    [[[UIAlertView alloc] initWithTitle:title message:message delegate:nil
                      cancelButtonTitle:@"OK" otherButtonTitles:nil] show];
}
static UITableViewCell *LTCell(UITableView *table, NSString *reuse) {
    UITableViewCell *cell = [table dequeueReusableCellWithIdentifier:reuse];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:reuse];
    cell.backgroundColor = LTBackground();
    cell.textLabel.textColor = [UIColor whiteColor];
    cell.detailTextLabel.textColor = [UIColor colorWithWhite:0.65 alpha:1.0];
    cell.selectionStyle = UITableViewCellSelectionStyleGray;
    return cell;
}
static NSString *LTArtists(NSDictionary *item) {
    NSMutableArray *names = [NSMutableArray array];
    for (NSDictionary *a in item[@"artists"]) if (a[@"name"]) [names addObject:a[@"name"]];
    return [names componentsJoinedByString:@", "];
}

@implementation LTPreviewPlayer {
    AVPlayer *_player;
}
+ (instancetype)sharedPlayer {
    static LTPreviewPlayer *shared; static dispatch_once_t once;
    dispatch_once(&once, ^{ shared = [[self alloc] init]; });
    return shared;
}
- (void)playPreviewURL:(NSString *)urlString {
    if (!urlString.length) return;
    [[AVAudioSession sharedInstance] setCategory:AVAudioSessionCategoryPlayback error:nil];
    [[AVAudioSession sharedInstance] setActive:YES error:nil];
    _player = [AVPlayer playerWithURL:[NSURL URLWithString:urlString]];
    [_player play];
}
- (void)stop { [_player pause]; _player = nil; }
@end

#pragma mark - Home (status + Connect devices)
@implementation LTHomeViewController {
    NSArray *_devices;
    NSString *_selectedDeviceID;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"LegacyTune";
    LTStyleTable(self.tableView);
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc]
        initWithBarButtonSystemItem:UIBarButtonSystemItemRefresh target:self action:@selector(loadDevices)];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(loadDevices)
                                                 name:@"LTAuthChanged" object:nil];
}
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; [self loadDevices]; }
- (void)loadDevices {
    if (![LTSpotifyClient sharedClient].isLoggedIn) { _devices = @[]; [self.tableView reloadData]; return; }
    [[LTSpotifyClient sharedClient] devicesWithCompletion:^(id json, NSError *error) {
        _devices = [json isKindOfClass:[NSDictionary class]] && [json[@"devices"] isKindOfClass:[NSArray class]] ? json[@"devices"] : @[];
        if (!_selectedDeviceID && _devices.count) _selectedDeviceID = _devices[0][@"id"];
        [self.tableView reloadData];
        if (error) LTShowMessage(self, @"Connect", error.localizedDescription);
    }];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)t { return 2; }
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s {
    return s == 0 ? 1 : MAX((NSInteger)_devices.count, 1);
}
- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s {
    return s == 0 ? @"Account" : @"Connect devices";
}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *cell = LTCell(table, @"home");
    cell.accessoryType = UITableViewCellAccessoryNone;
    if (ip.section == 0) {
        BOOL loggedIn = [LTSpotifyClient sharedClient].isLoggedIn;
        cell.textLabel.text = loggedIn ? @"Logged in" : @"Not logged in";
        cell.detailTextLabel.text = loggedIn
            ? @"Full playback runs on a Connect device (Premium rules apply)."
            : @"Set a Client ID and log in under Settings.";
    } else if (!_devices.count) {
        cell.textLabel.text = @"No Connect device found";
        cell.detailTextLabel.text = @"Open Spotify on another device, then refresh.";
    } else {
        NSDictionary *d = _devices[ip.row];
        cell.textLabel.text = d[@"name"];
        cell.detailTextLabel.text = [NSString stringWithFormat:@"%@%@  -  tap: play/pause",
            d[@"type"] ?: @"", [d[@"is_active"] boolValue] ? @" (active)" : @""];
        cell.accessoryType = [d[@"id"] isEqualToString:_selectedDeviceID]
            ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    }
    return cell;
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [table deselectRowAtIndexPath:ip animated:YES];
    if (ip.section != 1 || !_devices.count) return;
    NSDictionary *d = _devices[ip.row];
    _selectedDeviceID = d[@"id"];
    [table reloadData];
    LTSpotifyClient *client = [LTSpotifyClient sharedClient];
    if ([d[@"is_active"] boolValue]) {
        [client pauseOnDevice:_selectedDeviceID completion:^(id j, NSError *e) {
            if (e) LTShowMessage(self, @"Pause", e.localizedDescription); else [self loadDevices];
        }];
    } else {
        [client playURI:nil onDevice:_selectedDeviceID completion:^(id j, NSError *e) {
            if (e) LTShowMessage(self, @"Play", e.localizedDescription); else [self loadDevices];
        }];
    }
}
@end

#pragma mark - Search
@implementation LTSearchViewController {
    NSArray *_results;
    UISegmentedControl *_segments;
    NSDictionary *_pendingTrack;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Search";
    LTStyleTable(self.tableView);
    UISearchBar *bar = [[UISearchBar alloc] initWithFrame:CGRectMake(0, 0, 320, 44)];
    bar.placeholder = @"Tracks, playlists, podcasts";
    bar.delegate = self;
    bar.barStyle = UIBarStyleBlack;
    self.tableView.tableHeaderView = bar;
    _segments = [[UISegmentedControl alloc] initWithItems:@[@"Tracks", @"Playlists", @"Podcasts"]];
    _segments.selectedSegmentIndex = 0;
    _segments.tintColor = LTAccent();
    self.navigationItem.titleView = _segments;
}
- (void)searchBarSearchButtonClicked:(UISearchBar *)bar {
    [bar resignFirstResponder];
    NSArray *types = @[@"track", @"playlist", @"show"];
    NSArray *keys = @[@"tracks", @"playlists", @"shows"];
    NSInteger i = _segments.selectedSegmentIndex;
    [[LTSpotifyClient sharedClient] search:bar.text types:types[i] completion:^(id json, NSError *error) {
        _results = json[keys[i]][@"items"] ?: @[];
        [self.tableView reloadData];
        if (error) LTShowMessage(self, @"Search", error.localizedDescription);
    }];
}
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return _results.count; }
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)ip {
    NSDictionary *item = _results[ip.row];
    UITableViewCell *cell = LTCell(table, @"search");
    cell.textLabel.text = item[@"name"];
    NSString *sub = LTArtists(item);
    if (!sub.length) sub = item[@"publisher"] ?: item[@"owner"][@"display_name"] ?: item[@"description"] ?: @"";
    if (item[@"preview_url"] && item[@"preview_url"] != [NSNull null])
        sub = [sub stringByAppendingString:@"  -  30s preview available"];
    cell.detailTextLabel.text = sub;
    return cell;
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [table deselectRowAtIndexPath:ip animated:YES];
    NSDictionary *item = _results[ip.row];
    _pendingTrack = item;
    BOOL hasPreview = item[@"preview_url"] && item[@"preview_url"] != [NSNull null];
    UIActionSheet *sheet = [[UIActionSheet alloc] initWithTitle:item[@"name"] delegate:(id)self
        cancelButtonTitle:@"Cancel" destructiveButtonTitle:nil
        otherButtonTitles:hasPreview ? @"Play 30s preview" : nil, @"Play on Connect device", nil];
    [sheet showInView:self.view];
}
- (void)actionSheet:(UIActionSheet *)sheet clickedButtonAtIndex:(NSInteger)index {
    if (index == sheet.cancelButtonIndex) return;
    NSString *title = [sheet buttonTitleAtIndex:index];
    if ([title hasPrefix:@"Play 30s"]) {
        [[LTPreviewPlayer sharedPlayer] playPreviewURL:_pendingTrack[@"preview_url"]];
    } else {
        [[LTSpotifyClient sharedClient] devicesWithCompletion:^(id json, NSError *error) {
            NSArray *devices = [json isKindOfClass:[NSDictionary class]] && [json[@"devices"] isKindOfClass:[NSArray class]] ? json[@"devices"] : @[];
            if (!devices.count) { LTShowMessage(self, @"Connect", @"No Connect device found."); return; }
            [[LTSpotifyClient sharedClient] playURI:_pendingTrack[@"uri"]
                onDevice:devices[0][@"id"] completion:^(id j, NSError *e) {
                    if (e) LTShowMessage(self, @"Connect", e.localizedDescription);
                }];
        }];
    }
}
@end

#pragma mark - Library
@implementation LTLibraryViewController { NSArray *_playlists; }
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Library";
    LTStyleTable(self.tableView);
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc]
        initWithBarButtonSystemItem:UIBarButtonSystemItemRefresh target:self action:@selector(load)];
}
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; [self load]; }
- (void)load {
    if (![LTSpotifyClient sharedClient].isLoggedIn) { _playlists = @[]; [self.tableView reloadData]; return; }
    [[LTSpotifyClient sharedClient] myPlaylistsWithCompletion:^(id json, NSError *error) {
        _playlists = [json isKindOfClass:[NSDictionary class]] && [json[@"items"] isKindOfClass:[NSArray class]] ? json[@"items"] : @[];
        [self.tableView reloadData];
        if (error) LTShowMessage(self, @"Library", error.localizedDescription);
    }];
}
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s {
    return MAX((NSInteger)_playlists.count, 1);
}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *cell = LTCell(table, @"library");
    if (!_playlists.count) {
        cell.textLabel.text = @"No playlists";
        cell.detailTextLabel.text = @"Log in under Settings, then refresh.";
    } else {
        NSDictionary *p = _playlists[ip.row];
        cell.textLabel.text = p[@"name"];
        cell.detailTextLabel.text = [NSString stringWithFormat:@"%@ tracks - %@",
            p[@"tracks"][@"total"] ?: @0, p[@"owner"][@"display_name"] ?: @""];
    }
    return cell;
}
@end

#pragma mark - Settings
@implementation LTSettingsViewController {
    UITextField *_clientIDField;
    UITextField *_pairServerField;
    UITextField *_customDoHField;
    UISegmentedControl *_dohSegments;
    NSTimer *_pairTimer;
    NSString *_pairDeviceCode;
    NSInteger _pairAttempts;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Settings";
    LTStyleTable(self.tableView);
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(reload)
                                                 name:@"LTAuthChanged" object:nil];
}
- (void)reload { [self.tableView reloadData]; }
- (NSInteger)numberOfSectionsInTableView:(UITableView *)t { return 3; }
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s {
    return s == 0 ? 4 : (s == 1 ? 3 : 1);
}
- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s {
    return @[@"Spotify account (PKCE, no client secret; pair = local server)",
             @"DNS-over-HTTPS (diagnostic only, not DoH3)",
             @"About"][s];
}
- (UITextField *)fieldWithText:(NSString *)text placeholder:(NSString *)placeholder {
    UITextField *f = [[UITextField alloc] initWithFrame:CGRectMake(15, 7, 290, 30)];
    f.text = text; f.placeholder = placeholder; f.delegate = self;
    f.textColor = [UIColor whiteColor]; f.autocapitalizationType = UITextAutocapitalizationTypeNone;
    f.autocorrectionType = UITextAutocorrectionTypeNo; f.font = [UIFont systemFontOfSize:14];
    return f;
}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *cell = LTCell(table, [NSString stringWithFormat:@"s%ld-%ld", (long)ip.section, (long)ip.row]);
    cell.textLabel.text = nil; cell.detailTextLabel.text = nil;
    for (UIView *v in [cell.contentView.subviews copy]) [v removeFromSuperview];
    if (ip.section == 0 && ip.row == 0) {
        _clientIDField = [self fieldWithText:[LTSpotifyClient sharedClient].clientID
                                 placeholder:@"Your Spotify Client ID"];
        [cell.contentView addSubview:_clientIDField];
    } else if (ip.section == 0 && ip.row == 1) {
        _pairServerField = [self fieldWithText:[LTSpotifyClient sharedClient].pairServerURL
                                   placeholder:@"Pair server, e.g. http://192.168.1.10:8765"];
        _pairServerField.keyboardType = UIKeyboardTypeURL;
        [cell.contentView addSubview:_pairServerField];
    } else if (ip.section == 0 && ip.row == 2) {
        cell.textLabel.text = _pairTimer ? @"Pair login running - tap to cancel"
                                         : @"Pair login (local server)";
        cell.textLabel.textColor = LTAccent();
    } else if (ip.section == 0) {
        cell.textLabel.text = [LTSpotifyClient sharedClient].isLoggedIn ? @"Log out" : @"Log in with Spotify (browser)";
        cell.textLabel.textColor = LTAccent();
    } else if (ip.section == 1 && ip.row == 0) {
        _dohSegments = [[UISegmentedControl alloc] initWithItems:@[@"Off", @"Cloudflare", @"Google", @"Custom"]];
        _dohSegments.frame = CGRectMake(15, 7, 290, 30);
        _dohSegments.selectedSegmentIndex = [LTDoHResolver mode];
        _dohSegments.tintColor = LTAccent();
        [_dohSegments addTarget:self action:@selector(dohChanged:) forControlEvents:UIControlEventValueChanged];
        [cell.contentView addSubview:_dohSegments];
    } else if (ip.section == 1 && ip.row == 1) {
        _customDoHField = [self fieldWithText:[LTDoHResolver customURL]
                                  placeholder:@"Custom DoH URL (https://...)"];
        [cell.contentView addSubview:_customDoHField];
    } else if (ip.section == 1) {
        cell.textLabel.text = @"Test DoH lookup (api.spotify.com)";
        cell.textLabel.textColor = LTAccent();
    } else {
        cell.textLabel.text = @"LegacyTune 0.1.0";
        cell.detailTextLabel.text = @"Unofficial. Not affiliated with Spotify. "
            @"Free accounts: browsing, previews, Connect rules of Spotify apply. "
            @"DoH here is JSON-over-HTTPS diagnostics; it does not replace system DNS.";
        cell.detailTextLabel.numberOfLines = 0;
    }
    return cell;
}
- (CGFloat)tableView:(UITableView *)t heightForRowAtIndexPath:(NSIndexPath *)ip {
    return (ip.section == 2) ? 90 : 44;
}
- (void)dohChanged:(UISegmentedControl *)sender { [LTDoHResolver setMode:sender.selectedSegmentIndex]; }
- (BOOL)textFieldShouldReturn:(UITextField *)field { [field resignFirstResponder]; return YES; }
- (void)textFieldDidEndEditing:(UITextField *)field {
    if (field == _clientIDField) [[LTSpotifyClient sharedClient] setClientID:field.text];
    if (field == _pairServerField) [[LTSpotifyClient sharedClient] setPairServerURL:field.text];
    if (field == _customDoHField) [LTDoHResolver setCustomURL:field.text];
}

- (void)stopPairPolling {
    [_pairTimer invalidate]; _pairTimer = nil; _pairDeviceCode = nil;
    [self.tableView reloadData];
}
- (void)pairPollTick:(NSTimer *)timer {
    if (++_pairAttempts > 200) { // ~10 minutes at 3s interval
        [self stopPairPolling];
        LTShowMessage(self, @"Pair login", @"Timed out. Start Pair login again.");
        return;
    }
    [[LTSpotifyClient sharedClient] pollPairDeviceCode:_pairDeviceCode
        completion:^(id json, NSError *error) {
            if (!_pairTimer) return; // cancelled meanwhile
            if (error) return;       // transient network error: keep polling
            NSString *status = json[@"status"];
            if ([status isEqualToString:@"ready"]) {
                [self stopPairPolling];
                LTShowMessage(self, @"Pair login", @"Logged in. You can stop the pair server now.");
            } else if ([status isEqualToString:@"expired"] ||
                       [status isEqualToString:@"error"]) {
                [self stopPairPolling];
                LTShowMessage(self, @"Pair login",
                    json[@"error"] ?: @"Pair code expired. Start again.");
            }
        }];
}
- (void)startPairLogin {
    LTSpotifyClient *client = [LTSpotifyClient sharedClient];
    [client setClientID:_clientIDField.text];
    [client setPairServerURL:_pairServerField.text];
    [client startPairWithCompletion:^(id json, NSError *error) {
        if (error || !json[@"user_code"]) {
            LTShowMessage(self, @"Pair login",
                error.localizedDescription ?: json[@"error"] ?: @"Pair server error.");
            return;
        }
        _pairDeviceCode = json[@"device_code"];
        _pairAttempts = 0;
        NSTimeInterval interval = [json[@"interval"] doubleValue];
        if (interval < 1) interval = 3;
        _pairTimer = [NSTimer scheduledTimerWithTimeInterval:interval
            target:self selector:@selector(pairPollTick:) userInfo:nil repeats:YES];
        [self.tableView reloadData];
        NSString *message = [NSString stringWithFormat:
            @"Open this on your computer/phone browser:\n%@/pair/%@\n\n"
            @"Then approve the Spotify login there. This app waits and "
            @"logs in automatically.",
            client.pairServerURL, json[@"user_code"]];
        [[[UIAlertView alloc] initWithTitle:json[@"user_code"] message:message
            delegate:nil cancelButtonTitle:@"Waiting..." otherButtonTitles:nil] show];
    }];
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [table deselectRowAtIndexPath:ip animated:YES];
    [self.view endEditing:YES];
    if (ip.section == 0 && ip.row == 2) {
        if (_pairTimer) [self stopPairPolling]; else [self startPairLogin];
    } else if (ip.section == 0 && ip.row == 3) {
        LTSpotifyClient *client = [LTSpotifyClient sharedClient];
        if (client.isLoggedIn) { [client logout]; return; }
        NSURL *url = [client authorizationURL];
        if (!url) { LTShowMessage(self, @"Client ID", @"Enter your Spotify Client ID first."); return; }
        [[UIApplication sharedApplication] openURL:url];
    } else if (ip.section == 1 && ip.row == 2) {
        [LTDoHResolver lookupHost:@"api.spotify.com" completion:^(NSString *result, NSError *error) {
            LTShowMessage(self, @"DoH", error ? error.localizedDescription : result);
        }];
    }
}
@end
