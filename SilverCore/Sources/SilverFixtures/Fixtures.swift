/// Invented responses in the shape the site uses. None of these accounts or tweets are real.
public enum Fixtures {
    private static func user(_ id: String, _ name: String, _ handle: String, badge: String = "", bio: String = "") -> String {
        """
        {"result":{"__typename":"User","rest_id":"\(id)","is_blue_verified":\(!badge.isEmpty),
        "core":{"name":"\(name)","screen_name":"\(handle)","created_at":"Tue Mar 21 20:50:14 +0000 2006"},
        "verification":{"verified":false\(badge.isEmpty || badge == "Blue" ? "" : ",\"verified_type\":\"\(badge)\"")},
        "location":{"location":"The nest"},
        "legacy":{"description":"\(bio)","followers_count":15230,"friends_count":212,"statuses_count":4821,
        "entities":{"description":{"urls":[]},"url":{"urls":[{"url":"https://t.co/site","expanded_url":"https://example.com/","display_url":"example.com"}]}}}}}
        """
    }

    private static let wren = user("101", "Wren Example", "wren_example", badge: "Blue", bio: "Small bird, loud voice. Tea &amp; twigs.")
    private static let heron = user("102", "Harbour Heron", "harbourheron", badge: "Government")
    private static let finch = user("103", "Finch &amp; Co", "finchandco", badge: "Business")

    private static func tweet(
        _ id: String, _ user: String, _ text: String,
        entities: String = "{}", legacy: String = "", extra: String = ""
    ) -> String {
        """
        {"__typename":"Tweet","rest_id":"\(id)","core":{"user_results":\(user)},
        "views":{"count":"48213","state":"EnabledWithCount"}\(extra),
        "legacy":{"full_text":"\(text)","entities":\(entities),"favorite_count":1284,"retweet_count":96,
        "reply_count":31,"quote_count":7\(legacy)}}
        """
    }

    private static func content(_ tweet: String, promoted: Bool = false) -> String {
        """
        {"itemType":"TimelineTweet","tweet_results":{"result":\(tweet)}\(promoted ? ",\"promotedMetadata\":{\"impressionId\":\"1\"}" : "")}
        """
    }

    private static func entry(_ id: String, _ content: String) -> String {
        "{\"entryId\":\"\(id)\",\"content\":{\"entryType\":\"TimelineTimelineItem\",\"itemContent\":\(content)}}"
    }

    private static func module(_ id: String, _ contents: [String]) -> String {
        let items = contents.enumerated().map { "{\"entryId\":\"\(id)-item-\($0)\",\"item\":{\"itemContent\":\($1)}}" }
        return "{\"entryId\":\"\(id)\",\"content\":{\"entryType\":\"TimelineTimelineModule\",\"items\":[\(items.joined(separator: ","))]}}"
    }

    private static func cursor(_ value: String) -> String {
        "{\"entryId\":\"cursor-bottom-1\",\"content\":{\"entryType\":\"TimelineTimelineCursor\",\"cursorType\":\"Bottom\",\"value\":\"\(value)\"}}"
    }

    private static func instructions(_ entries: [String], before: String = "") -> String {
        "{\"instructions\":[\(before){\"type\":\"TimelineAddEntries\",\"entries\":[\(entries.joined(separator: ","))]}]}"
    }

    private static let plain = tweet(
        "2005000000000000001", wren,
        "Morning! Tea &amp; twigs with @harbourheron &lt;3 #birdsong https://t.co/abc123",
        entities: """
        {"urls":[{"url":"https://t.co/abc123","expanded_url":"https://x.com/harbourheron/status/2005000000000000002","display_url":"x.com/harbourheron/s…"}],
        "user_mentions":[{"screen_name":"HarbourHeron"}],"hashtags":[{"text":"birdsong"}]}
        """)

    private static let photo = tweet(
        "2005000000000000002", heron, "High tide at the harbour. https://t.co/pic1",
        legacy: """
        ,"extended_entities":{"media":[{"id_str":"m1","type":"photo","url":"https://t.co/pic1","media_url_https":"https://pbs.twimg.com/media/example.jpg",
        "ext_alt_text":"Waves against a harbour wall","original_info":{"width":1600,"height":1200}}]}
        """)

    private static let poll = tweet(
        "2005000000000000003", finch, "Best seed?",
        extra: """
        ,"card":{"rest_id":"card://1","legacy":{"name":"poll3choice_text_only","binding_values":[
        {"key":"choice1_label","value":{"string_value":"Sunflower"}},{"key":"choice1_count","value":{"string_value":"610"}},
        {"key":"choice2_label","value":{"string_value":"Nyjer"}},{"key":"choice2_count","value":{"string_value":"290"}},
        {"key":"choice3_label","value":{"string_value":"Millet"}},{"key":"choice3_count","value":{"string_value":"100"}},
        {"key":"counts_are_final","value":{"boolean_value":true}}]}}
        """)

    private static let quoting = tweet(
        "2005000000000000004", finch, "This view never gets old https://t.co/quo1",
        legacy: ",\"is_quote_status\":true,\"quoted_status_permalink\":{\"url\":\"https://t.co/quo1\"}",
        extra: ",\"quoted_status_result\":{\"result\":\(photo)}")

    private static let retweet = tweet(
        "2005000000000000005", heron, "RT @wren_example: cut off…",
        legacy: ",\"retweeted_status_result\":{\"result\":{\"__typename\":\"TweetWithVisibilityResults\",\"tweet\":\(long)}}")

    private static let long = tweet(
        "2005000000000000006", wren, "A long story, cut off…",
        extra: """
        ,"note_tweet":{"note_tweet_results":{"result":{"text":"A long story about a wren who flew across the whole valley, stopped for tea, and told everybody about it in far more than the usual number of characters.","entity_set":{}}}}
        """)

    private static let reply = tweet(
        "2005000000000000007", heron, "@wren_example Save me a cup",
        entities: "{\"user_mentions\":[{\"screen_name\":\"wren_example\"}]}",
        legacy: ",\"display_text_range\":[14,27],\"in_reply_to_screen_name\":\"wren_example\"")

    private static let video = tweet(
        "2005000000000000008", wren, "Dawn chorus, with sound https://t.co/vid1",
        legacy: """
        ,"extended_entities":{"media":[{"id_str":"m2","type":"video","url":"https://t.co/vid1","media_url_https":"https://pbs.twimg.com/media/example2.jpg",
        "original_info":{"width":1280,"height":720},"video_info":{"duration_millis":42500,"variants":[
        {"content_type":"video/mp4","bitrate":832000,"url":"https://video.twimg.com/low.mp4"},
        {"content_type":"video/mp4","bitrate":2176000,"url":"https://video.twimg.com/high.mp4"}]}}]}
        """)

    private static let link = tweet(
        "2005000000000000009", finch, "New on the blog https://t.co/blog",
        entities: "{\"urls\":[{\"url\":\"https://t.co/blog\",\"expanded_url\":\"https://example.com/feeders\",\"display_url\":\"example.com/feeders\"}]}",
        extra: """
        ,"card":{"legacy":{"name":"summary_large_image","url":"https://t.co/blog","binding_values":[
        {"key":"title","value":{"string_value":"Choosing a feeder"}},{"key":"description","value":{"string_value":"What finches look for."}},
        {"key":"vanity_url","value":{"string_value":"example.com"}},{"key":"card_url","value":{"string_value":"https://t.co/blog"}}]}}
        """)

    private static let ad = tweet("2005000000000000099", finch, "BUY SEED NOW")

    public static let home = "{\"data\":{\"home\":{\"home_timeline_urt\":" + instructions([
        entry("tweet-2005000000000000001", content(plain)),
        entry("promoted-tweet-2005000000000000099", content(ad, promoted: true)),
        entry("tweet-2005000000000000004", content(quoting)),
        entry("tweet-2005000000000000005", content(retweet)),
        module("home-conversation-1", [content(plain), content(reply)]),
        entry("tweet-2005000000000000003", content(poll)),
        entry("tweet-2005000000000000008", content(video)),
        entry("tweet-2005000000000000009", content(link)),
        "{\"entryId\":\"something-new-1\",\"content\":{\"entryType\":\"NobodyKnows\",\"stuff\":[1,2,3]}}",
        cursor("next"),
    ]) + "}}}"

    public static let thread = "{\"data\":{\"threaded_conversation_with_injections_v2\":" + instructions([
        entry("tweet-2005000000000000001", content(plain)),
        module("conversationthread-7", [content(reply)]),
        module("conversationthread-8", [content(ad, promoted: true)]),
        entry("tweet-5", "{\"itemType\":\"TimelineTweet\",\"tweet_results\":{\"result\":{\"__typename\":\"TweetTombstone\",\"tombstone\":{\"text\":{\"text\":\"This Post was deleted by the Post author. Learn more\"}}}}}"),
    ]) + "}}"

    public static let userTweets = "{\"data\":{\"user\":{\"result\":{\"timeline\":{\"timeline\":" + instructions(
        [entry("tweet-2005000000000000006", content(long)), entry("tweet-2005000000000000008", content(video)), cursor("next")],
        before: "{\"type\":\"TimelinePinEntry\",\"entry\":\(entry("tweet-2005000000000000001", content(plain)))},"
    ) + "}}}}}"

    public static let profile = "{\"data\":{\"user\":\(wren)}}"

    public static let end = "{\"data\":{\"home\":{\"home_timeline_urt\":" + instructions([cursor("same")]) + "}}}"
}
