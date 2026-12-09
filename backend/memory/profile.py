"""Two current learner preferences. Keep short, attributable values and their revisions."""
import re


# Fields are stable; the goal or topic itself is open vocabulary.
GOAL = re.compile(r"(?:(?i:my (?:current |new )?(?:English )?speaking goal is (?:to )?)|"
                  r"我(?:现在|目前)?的(?:英语)?口语目标(?:改成|改为|是))\s*(.+)")
TOPIC = re.compile(r"(?:(?i:my (?:current )?favou?rite (?:conversation|discussion) topic is )|"
                   r"我(?:平时)?最喜欢聊(?:的(?:话题|主题)是)?)\s*(.+)")
WITHDRAW_GOAL = re.compile(r"I (?:no longer have|don't (?:currently )?have) (?:a |a fixed )?speaking goal|"
                           r"我(?:现在|目前|暂时)?没有(?:固定的?|明确的?)?(?:英语)?口语目标", re.I)
WITHDRAW_TOPIC = re.compile(r"I (?:no longer have|don't have) a favou?rite conversation topic|"
                            r"我(?:现在|目前|暂时)?没有(?:固定的?|最喜欢的)?聊天话题", re.I)
EXAMPLE = re.compile(r"for (?:example|instance)|(?:my own|an?) example|造句|举例|例句|课本|例如|比如", re.I)
FEEDBACK_ACTION = (r"(?:(?:please )?(?:correct me|give me (?:feedback|corrections)|"
                   r"save (?:my )?(?:feedback|corrections))|i (?:prefer|want) (?:my )?(?:feedback|corrections))")
ZH_REQUEST = r"(?:(?:我希望你|我想让你|请你|请)(?:在)?)?"
AFTER_CHAT = re.compile(
    rf"{FEEDBACK_ACTION} (?:until )?after (?:our |the |each )?(?:chat|call|conversation)|"
    rf"{ZH_REQUEST}(?:等)?(?:聊完|聊天结束|通话结束)(?:后|以后|之后)?(?:再)?(?:给我反馈|帮我纠错|纠错)|"
    r"(?:把)?纠错(?:留到|放到)(?:聊完|聊天结束后|通话结束后)(?:再说|再做)?吧?", re.I)
DURING_CHAT = re.compile(
    rf"{FEEDBACK_ACTION} (?:as we (?:talk|speak)|while (?:we talk|i speak)|"
    rf"during (?:our |the |each )?(?:chat|call|conversation)|right away)|"
    rf"{ZH_REQUEST}(?:边聊边|聊天时(?:直接|就)?|通话时(?:直接|就)?)(?:帮我)?纠错", re.I)
TEMPORARY_FEEDBACK = re.compile(r"\b(?:just|only) (?:for )?(?:today|this (?:exercise|call|chat))\b|"
                                r"只限今天|仅限这次|这次练习|今天先", re.I)


def learner_update(sentence, utterance):
    if EXAMPLE.search(utterance) or any(mark in utterance for mark in ('"', '“', '”', '「', '」')):
        return None
    if not TEMPORARY_FEEDBACK.search(utterance):
        if AFTER_CHAT.fullmatch(sentence):
            return "user", "feedback_timing", "after_chat"
        if DURING_CHAT.fullmatch(sentence):
            return "user", "feedback_timing", "during_chat"
    if WITHDRAW_GOAL.fullmatch(sentence):
        return "user", "speaking_goal", None
    if WITHDRAW_TOPIC.fullmatch(sentence):
        return "user", "preferred_topic", None
    for field, pattern in (("speaking_goal", GOAL), ("preferred_topic", TOPIC)):
        match = pattern.fullmatch(sentence)
        if not match:
            continue
        value = match[1].strip()
        if (not value or len(value) > 100 or len(value.split()) > 16 or
                any(c in value for c in ',，:：/“”"') or
                re.search(r"\b(?:because|unless|instead|for now|just for today|no longer|anything but)\b|"
                          r"因为|暂定|只限今天|^(?:什么|谁|哪[个些]|不是|不再)|[吗呢]$", value, re.I)):
            return None
        return "user", field, value
    return None


def profile_question(question):
    text = question.strip().rstrip(".?？。").strip()
    if re.fullmatch(r"when (?:should (?:you|vela) correct (?:me|my (?:English )?mistakes)|"
                    r"do I (?:want|prefer) (?:feedback|corrections))|"
                    r"我(?:希望|想让)你什么时候(?:给我反馈|纠错)", text, re.I):
        return "user/feedback_timing"
    if re.fullmatch(r"what(?: is|'s) my (?:current )?(?:English )?speaking goal|"
                    r"我(?:现在|目前)?的(?:英语)?口语目标是什么", text, re.I):
        return "user/speaking_goal"
    if re.fullmatch(r"what(?: is|'s) my favou?rite (?:conversation|discussion) topic|"
                    r"what do I most like (?:talking|to talk) about|我(?:平时)?最喜欢聊什么|"
                    r"我最喜欢的聊天话题是什么", text, re.I):
        return "user/preferred_topic"
    return None
