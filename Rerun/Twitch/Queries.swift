/// Every question the app asks Twitch. When something stops loading, Twitch has probably
/// renamed a field here: run the "Check against Twitch" workflow to see which.
enum Queries {
    private static let channelFields = """
        fragment ChannelFields on User {
          id login displayName profileImageURL(width: 300)
          stream { id title viewersCount createdAt previewImageURL game { displayName } }
        }
        """

    private static let videoFields = """
        fragment VideoFields on Video {
          id title lengthSeconds createdAt broadcastType viewCount previewThumbnailURL status
          game { displayName }
          owner { id login displayName profileImageURL(width: 300) }
          self { viewingHistory { position updatedAt } }
        }
        """

    static let viewer = """
        query Viewer { currentUser { id login displayName profileImageURL(width: 300) } }
        """

    static let subscriptions = """
        query Subscriptions($after: Cursor) {
          currentUser {
            subscriptionBenefits(first: 100, after: $after, criteria: {filter: ALL}) {
              edges { cursor node { tier user { ...ChannelFields } } }
              pageInfo { hasNextPage }
            }
          }
        }
        \(channelFields)
        """

    static let following = """
        query Following($after: Cursor) {
          currentUser {
            follows(first: 100, after: $after, order: DESC) {
              edges { cursor node { ...ChannelFields self { subscriptionBenefit { tier } } } }
              pageInfo { hasNextPage }
            }
          }
        }
        \(channelFields)
        """

    static let liveFollows = """
        query LiveFollows {
          currentUser {
            followedLiveUsers(first: 50) { edges { node { ...ChannelFields } } }
          }
        }
        \(channelFields)
        """

    static let followedVideos = """
        query FollowedVideos {
          currentUser {
            followedVideos(first: 50, types: [ARCHIVE], sort: TIME) { edges { node { ...VideoFields } } }
          }
        }
        \(videoFields)
        """

    static let recentlyWatched = """
        query RecentlyWatched {
          currentUser {
            viewedVideos(first: 30) { edges { node { ...VideoFields } } }
          }
        }
        \(videoFields)
        """

    /// The newest broadcasts of several channels at once.
    static let latestVideos = """
        query LatestVideos($ids: [ID!], $first: Int) {
          users(ids: $ids) {
            videos(first: $first, types: [ARCHIVE], sort: TIME) { edges { node { ...VideoFields } } }
          }
        }
        \(videoFields)
        """

    static let channel = """
        query ChannelPage($login: String) {
          user(login: $login) {
            ...ChannelFields
            description bannerImageURL
            followers { totalCount }
            self { subscriptionBenefit { tier } }
          }
        }
        \(channelFields)
        """

    static let channelVideos = """
        query ChannelVideos($login: String, $types: [BroadcastType!], $sort: VideoSort, $after: Cursor) {
          user(login: $login) {
            videos(first: 40, after: $after, types: $types, sort: $sort) {
              edges { cursor node { ...VideoFields } }
              pageInfo { hasNextPage }
              totalCount
            }
          }
        }
        \(videoFields)
        """

    /// What the player needs on top of the video itself.
    static let videoExtras = """
        query VideoExtras($id: ID) {
          video(id: $id) {
            seekPreviewsURL
            moments(first: 100, sort: ASC, types: [GAME_CHANGE], momentRequestType: VIDEO_CHAPTER_MARKERS) {
              edges {
                node {
                  positionMilliseconds
                  details { ... on GameChangeMomentDetails { game { displayName } } }
                }
              }
            }
          }
        }
        """

    static let search = """
        query Search($text: String!) {
          searchUsers(userQuery: $text, first: 30) { edges { node { ...ChannelFields } } }
        }
        \(channelFields)
        """

    static let popular = """
        query Popular {
          streams(first: 24) { edges { node { broadcaster { ...ChannelFields } } } }
        }
        \(channelFields)
        """

    static let channelsByLogin = """
        query ChannelsByLogin($logins: [String!]) { users(logins: $logins) { ...ChannelFields } }
        \(channelFields)
        """

    static let liveToken = """
        query LiveToken($login: String!, $platform: String!, $player: String!) {
          streamPlaybackAccessToken(channelName: $login, params: {platform: $platform, playerType: $player}) {
            value signature
          }
        }
        """

    static let videoToken = """
        query VideoToken($id: ID!, $platform: String!, $player: String!) {
          videoPlaybackAccessToken(id: $id, params: {platform: $platform, playerType: $player}) {
            value signature
          }
        }
        """
}
