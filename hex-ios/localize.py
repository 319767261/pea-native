# 一次性中文化补丁：把 hex iOS 原型里的英文界面文案换成简体中文。
# 只处理字符串字面量，不碰逻辑（已确认代码里没有拿这些文案做比较）。
import os, re, sys, json

ROOT = "/workspace/PeaNative/hex-ios"

M = {
    # ---- 主界面 ----
    "End warm microphone session": "结束麦克风保温",
    "Preparing model…": "正在准备模型…",
    "Allow microphone access…": "正在请求麦克风权限…",
    "Copied": "已复制",
    "Copy": "复制",
    "Clear": "清空",
    "Keep mic warm": "保持麦克风预热",
    "Style": "听写风格",
    "Return to": "返回应用",
    "Swipe back": "滑动返回",
    "Edit apps…": "编辑应用…",
    "Bluetooth microphone": "蓝牙麦克风",
    "Keyboard settings": "键盘设置",
    "Test keyboard…": "在这里试打字…",
    "Try again": "重试",
    "Swipe bar to return": "上滑返回原应用",
    "Swipe": "滑动",
    "Dictate": "开始听写",
    "Transcribing…": "正在转写…",
    "Ready": "就绪",
    "Allow microphone access": "允许麦克风权限",
    "Settings": "设置",
    "Done": "完成",
    "Cancel": "取消",
    "Delete": "删除",
    "Close": "关闭",
    "None": "无",
    "space": "空格",

    # ---- 键盘设置卡 ----
    "Keyboard setup": "键盘设置",
    "Hex Keyboard": "Hex 键盘",
    "Allow Full Access": "允许完全访问",
    "Microphone": "麦克风",
    "Allow": "允许",
    "Speech model": "语音模型",
    "Open Settings": "打开设置",
    "Added": "已添加",
    "Not added": "未添加",
    "Not verified": "未验证",
    "Allowed": "已允许",
    "Off": "关闭",
    "Required": "需要",
    "Failed": "失败",
    "Preparing": "准备中",
    "Apple Speech": "Apple 语音",
    "Local speech": "本地语音",

    # ---- 键盘条 ----
    "Next keyboard": "切换键盘",
    "Open Hex": "打开 Hex",
    "Return app": "返回应用",
    "Cancel dictation": "取消听写",
    "Dictation styles": "听写风格",
    "Dictate with Hex": "用 Hex 听写",
    "Open Hex to dictate": "打开 Hex 开始听写",
    "Hold to dictate, hold and slide for styles": "按住说话，按住上滑换风格",
    "Changes the dictation style": "切换听写风格",
    "Inserting…": "正在插入…",
    "Transcribing": "正在转写",
    "Undo dictation": "撤销听写",
    "Set up Hex": "设置 Hex",
    "Set up": "去设置",
    "Allow Full Access to dictate with Hex": "开启完全访问才能用 Hex 听写",
    "Allow Full Access: Settings › Apps › Hex › Keyboards": "允许完全访问：设置 › App › Hex › 键盘",
    "Open Hex to dictate, then come back": "先打开 Hex 听写，再切回来",
    "Finish dictation": "结束听写",
    "Cancel dictation": "取消听写",
    "Stop": "停止",

    # ---- 实验功能 / 词表 ----
    "Experiments": "实验功能",
    "Full keyboard": "全键盘",
    "Type with Hex, with a Hex key to dictate": "用 Hex 打字，Hex 键直接听写",
    "Clean up with Apple Intelligence": "用 Apple 智能整理",
    "Fix misheard words and spoken corrections on device": "在设备上修正听错的词与口述纠错",
    "Custom vocabulary": "自定义词表",
    "Spell names and terms your way": "让名字和术语按你的写法出现",
    "Not available on this iPhone": "此 iPhone 不可用",
    "Requires iOS 26": "需要 iOS 26",
    "Turn on Apple Intelligence in Settings": "请在设置中开启 Apple 智能",
    "Apple Intelligence is getting ready": "Apple 智能正在准备",
    "Apple Intelligence is unavailable": "Apple 智能不可用",
    "Add a word or phrase": "添加单词或短语",
    "Up to 100 terms": "最多 100 条",
    "Too long": "太长了",
    "Needs at least two letters or digits": "至少需要两个字母或数字",
    "Already in the list": "列表里已经有了",
    "Hex fixes the spelling of listed words when it hears them. ": "听到词表里的词时，Hex 会按你写的拼法输出。",
    "It can't teach the speech engine new sounds, so a word heard ": "但它没法教语音引擎新的发音，所以听成别的音的词",
    "as something different stays as it is.": "仍会保持原样。",

    # ---- 听写状态 / 错误 ----
    "Recording on this iPhone": "正在此 iPhone 上录音",
    "Transcribing locally…": "正在本地转写…",
    "Copied to clipboard": "已复制到剪贴板",
    "Checking model files": "正在检查模型文件",
    "Checking microphone": "正在检查麦克风",
    "Microphone access is off. Allow it in Settings to dictate.": "麦克风权限已关闭，请到设置里允许后再听写。",
    "Microphone access is off. Allow it in Settings.": "麦克风权限已关闭，请到设置里允许。",
    "Recording stopped unexpectedly.": "录音意外中断。",
    "Timed out": "已超时",
    "Speech Recognition access is required to use Apple Speech.": "使用 Apple 语音需要「语音识别」权限。",
    "Apple Speech did not detect any speech.": "Apple 语音没有识别到说话内容。",
    "Apple Speech is not available for your preferred languages on this iPhone.": "这个 iPhone 上，Apple 语音不支持你的首选语言。",
    "Preheating Apple Speech": "正在预热 Apple 语音",
    "Apple Speech ready": "Apple 语音已就绪",
    "Parakeet V2 is not ready.": "Parakeet V2 还没准备好。",
    "Parakeet did not detect any speech.": "Parakeet 没有识别到说话内容。",
    "Downloading Apple \\(Self.displayName(for: locale)) speech": "正在下载 Apple \\(Self.displayName(for: locale)) 语音",
    "Downloading file \\(min(completedFiles + 1, totalFiles)) of \\(totalFiles)": "正在下载第 \\(min(completedFiles + 1, totalFiles))/ \\(totalFiles) 个文件",
    "Compiling \\(modelName)": "正在编译 \\(modelName)",
    "Prepare \\(engineName)": "准备 \\(engineName)",
    "Preparing \\(engineName)": "正在准备 \\(engineName)",
    "Start dictation": "开始听写",
    "Start \\(.applicationName) dictation": "在 \\(.applicationName) 里开始听写",
    "Dictate with \\(.applicationName)": "用 \\(.applicationName) 听写",
    "Warm \\(.applicationName) keyboard": "\\(.applicationName) 键盘保温",
    "Start \\(.applicationName) session": "开始 \\(.applicationName) 会话",
    "Warm keyboard": "键盘保温",
    "One shot": "单次",
    "5 minutes": "5 分钟",
    "15 minutes": "15 分钟",
    "1 hour": "1 小时",
    "Warm Hex Keyboard": "Hex 键盘保温",
    "Starts Hex's warm microphone session so the keyboard can dictate without switching apps.": "让 Hex 保持麦克风预热，键盘听写时不用来回切 App。",
    "Starts recording on first press, then transcribes locally and copies to the clipboard on second press.": "第一次按下开始录音，再按一次在本地转写并复制到剪贴板。",
    "Starts or finishes on-device dictation and copies the text.": "开始或结束本机听写，并把文字复制到剪贴板。",
    "Stops recording, transcribes on device, and copies the text.": "停止录音，在设备上转写，并复制文字。",
    "Discards the active Hex recording.": "丢弃当前这段 Hex 录音。",
    "In the keyboard": "键盘内",
    "More apps": "更多应用",
    "Return apps": "返回的应用",

    # ---- 风格 ----
    "Polished": "润色",
    "Casual": "口语",
    "Notes": "笔记",
    "Verbatim": "原文",
    "Clean punctuation and filler trim": "规范标点，去掉口头语",
    "Lowercase texting, no trailing period": "全小写聊天风，句末不加句号",
    "Spoken bullets and line breaks": "说出「项目符号」「换行」即生效",
    "Exact words from the model": "保留模型的原始输出",
}

def apply():
    changed = 0
    used = set()
    for root, dirs, files in os.walk(ROOT):
        if "Tests" in root:
            continue
        for name in files:
            if not name.endswith(".swift"):
                continue
            path = os.path.join(root, name)
            src = open(path, encoding="utf-8").read()
            out = src
            for en, zh in M.items():
                token = '"' + en + '"'
                if token in out:
                    out = out.replace(token, '"' + zh + '"')
                    used.add(en)
                    changed += 1
            if out != src:
                open(path, "w", encoding="utf-8").write(out)
    missing = [k for k in M if k not in used]
    print("替换次数:", changed)
    print("没有命中的词条（可能是猜的）:", len(missing))
    for k in missing:
        print("  -", k)

if __name__ == "__main__":
    apply()
