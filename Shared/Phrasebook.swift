import Foundation

/// Only complete, context-free English messages are eligible for an instant translation.
enum Phrasebook {
    private static let simple: [String: String] = [
        "这也太真实了":"That's too real.", "太真实了":"Too real.", "笑死我了":"I'm dying.",
        "这不就是我吗":"That's literally me.", "我也是":"Same here.", "有道理":"Fair point.",
        "太离谱了":"That's ridiculous.", "没绷住":"I couldn't keep a straight face.", "学到了":"Good to know.",
        "你好": "Hello!", "你好吗": "How are you?", "谢谢": "Thank you!", "谢谢你": "Thank you!",
        "早上好": "Good morning!", "明天见": "See you tomorrow!", "再见": "See you!",
        "好的": "Sounds good.", "没问题": "No problem.", "我到了": "I’m here.",
        "我在路上": "I’m on my way.", "等一下": "Just a second.", "明天几点开会": "What time is the meeting tomorrow?",
        "你今天有空吗": "Are you free today?", "我同意": "I agree.", "辛苦了": "Thanks for all your hard work.",
        "你先忙": "I’ll let you get back to it.", "不急": "No rush.", "慢慢来": "Take your time.",
        "我快到了": "I’m almost there.", "你到哪了": "Where are you now?", "我这就来": "I’m on my way.",
        "我都行": "I’m good with whatever.", "到时候见": "See you then.", "回头聊": "Talk to you later.",
        "我刚看到消息": "I just saw your message.", "没事的": "It’s all good.", "算我一个": "Count me in.",
        "我来搞定": "I’ve got this.", "我来处理": "I’ll take care of it.", "麻烦你看一下": "Could you take a look?",
        "我刚才没听清": "I didn’t catch that.", "笑死了": "I’m dying.", "真的假的": "Seriously?"
    ]
    private static let quickEnglish: [String:String] = [
        "我在路上了":"I'm on my way.", "我在路上":"I'm on my way.", "我到家了":"I'm home.",
        "我已经到家了":"I'm home now.", "我马上回来":"I'll be right back.",
        "我这就来":"I'm on my way.", "我刚看到消息":"I just saw your message.",
        "不用等我":"Don't wait for me.", "等我一下":"Give me a second.",
        "稍等一下":"Just a second.", "稍等我一下":"Give me a second.",
        "谢谢你":"Thank you!", "不客气":"You're welcome.", "不用谢":"You're welcome.",
        "不着急":"No rush.", "慢慢来":"Take your time.", "晚点聊":"Talk to you later.",
        "回头见":"See you later.", "明天见":"See you tomorrow.", "明天见！":"See you tomorrow!",
        "早上好":"Good morning!", "晚安":"Good night!", "祝你好运":"Good luck!",
        "周末愉快":"Have a great weekend!", "生日快乐":"Happy birthday!"
    ]
    // Fixed, reviewed examples from gemini-helium, Dec 27 2026. No
    // user drafts or learned phrases. Match punctuation and case exactly.
    private static let heliumEnglish: [String:String] = [
        "我在路上了": "I'm on my way",
        "我在路上": "I'm on my way.",
        "我快到了": "Almost there",
        "我到了": "I'm here",
        "我到家了": "I'm home.",
        "我已经到家了": "I'm home already",
        "我马上回来": "I'll be right back.",
        "我这就来": "I'm on my way.",
        "我刚看到消息": "I just saw your message.",
        "等我一下": "Give me a sec",
        "稍等一下": "Just a sec",
        "稍等我一下": "Give me just a second.",
        "谢谢": "Thanks",
        "谢谢你": "Thank you",
        "谢谢你！": "Thank you!",
        "不客气": "You're welcome",
        "不用谢": "You're welcome!",
        "不着急": "No rush",
        "不急": "No rush",
        "慢慢来": "Take your time",
        "晚点聊": "Talk later",
        "回头见": "See you later",
        "明天见": "See you tomorrow",
        "明天见！": "See you tomorrow!",
        "早上好": "Good morning",
        "晚安": "Good night",
        "祝你好运": "Good luck!",
        "周末愉快": "Have a good weekend!",
        "生日快乐": "Happy birthday!",
        "生日快乐！": "Happy birthday!",
        "没问题": "No problem",
        "没关系": "No worries.",
        "我也是": "Me too.",
        "我同意": "I agree.",
        "算我一个": "Count me in",
        "有道理": "Makes sense.",
        "我也是这么想的": "I was thinking the same thing.",
        "我还以为只有我这样": "I thought it was just me",
        "我也想知道": "I'd like to know too.",
        "我来处理": "I'll handle it.",
        "我都行": "I'm good with whatever",
        "我没听清": "I didn't catch that.",
        "我刚看到": "I just saw this",
        "这就去试试": "Going to try it right now.",
        "我也遇到过这个问题": "I ran into that problem too.",
        "我也想试试": "I wanna try it too.",
        "终于等到了": "Finally!",
        "太感谢了！": "Thanks so much!",
        "这个太实用了": "This is so useful.",
        "这个真的有用": "This actually works",
        "我刚试了一下": "I just tried it.",
        "有链接吗": "Do you have a link?",
        "能发个链接吗？": "Can you send me the link?",
        "我试试看": "I'll give it a try",
        "我去试试": "I'll go try it.",
        "我也是刚知道": "I just found out too",
        "我也这么觉得": "I think so too",
        "我懂你意思了": "I get what you mean.",
    ]
    static func instant(_ job: Job) -> String? {
        guard job.language == .english, job.mode == .translate,
              job.previousTranslation == nil, job.draft.utf8.count <= 48 else { return nil }
        if job.engine == .helium { return heliumEnglish[job.draft] }
        guard job.engine == .deepSeek else { return nil }
        return quickEnglish[job.draft]
    }

    static func match(_ job: Job) -> [Suggestion]? {
        guard job.engine == .apple, job.language == .english else { return nil }
        let text = job.draft.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        if job.tone != .social, let line = simple[text] {
            return [.init(text: line, meaning: text)]
        }
        return nil
    }
}
