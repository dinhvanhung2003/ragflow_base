import re

_CJK = re.compile(r"[\u4e00-\u9fff]")
_NUM = re.compile(r"^[+-]?(?:\d+(?:\.\d*)?|\.\d+)$")
_ALPHA = re.compile(r"^[A-Za-z]+$")


def is_chinese(s):
    return bool(s and _CJK.search(str(s)))


def is_number(s):
    return bool(s and _NUM.match(str(s).strip()))


def is_alphabet(s):
    return bool(s and _ALPHA.match(str(s).strip()))


def naive_qie(txt):
    txt = str(txt or "")
    return " ".join(re.findall(r"\w+", txt, flags=re.UNICODE))


class RagTokenizer:
    def __init__(self):
        self._tradi2simp = lambda s: s
        self._strQ2B = lambda s: s

    def tokenize(self, line):
        return naive_qie(line).lower()

    def fine_grained_tokenize(self, tks):
        return naive_qie(tks).lower()

    def tag(self, text):
        return ""

    def freq(self, text):
        return 1
