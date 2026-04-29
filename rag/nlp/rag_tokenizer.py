#
#  Copyright 2024 The InfiniFlow Authors. All Rights Reserved.
#
#  Licensed under the Apache License, Version 2.0 (the "License");
#  you may not use this file except in compliance with the License.
#  You may obtain a copy of the License at
#
#      http://www.apache.org/licenses/LICENSE-2.0
#
#  Unless required by applicable law or agreed to in writing, software
#  distributed under the License is distributed on an "AS IS" BASIS,
#  WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
#  See the License for the specific language governing permissions and
#  limitations under the License.
#

import re
import unicodedata

try:
    import infinity.rag_tokenizer as _inf_tok
except Exception:  # pragma: no cover
    _inf_tok = None


VIETNAMESE_HINT_RE = re.compile(r"[ăâđêôơưĂÂĐÊÔƠƯ]|[à-ỹÀ-Ỹ]")


def _normalize_vi_text(text: str) -> str:
    text = unicodedata.normalize("NFKC", text)
    text = text.lower()
    # Keep Unicode word characters so Vietnamese letters remain intact.
    text = re.sub(r"[^\w]+", " ", text, flags=re.UNICODE)
    text = re.sub(r"\s+", " ", text, flags=re.UNICODE).strip()
    return text


def _looks_like_vietnamese(text: str) -> bool:
    if not text:
        return False
    return bool(VIETNAMESE_HINT_RE.search(text))


class RagTokenizer(_inf_tok.RagTokenizer if _inf_tok else object):

    def tokenize(self, line: str) -> str:
        from common import settings # moved from the top of the file to avoid circular import
        if settings.DOC_ENGINE_INFINITY:
            return line
        if _inf_tok is None or _looks_like_vietnamese(line):
            return _normalize_vi_text(line)
        return super().tokenize(line)

    def fine_grained_tokenize(self, tks: str) -> str:
        from common import settings # moved from the top of the file to avoid circular import
        if settings.DOC_ENGINE_INFINITY:
            return tks
        if _inf_tok is None or _looks_like_vietnamese(tks):
            return _normalize_vi_text(tks)
        return super().fine_grained_tokenize(tks)

    def tag(self, *args, **kwargs):
        if _inf_tok is None:
            return []
        return super().tag(*args, **kwargs)

    def freq(self, *args, **kwargs):
        if _inf_tok is None:
            return {}
        return super().freq(*args, **kwargs)

    def _tradi2simp(self, s: str) -> str:
        if _inf_tok is None:
            return s
        return super()._tradi2simp(s)

    def _strQ2B(self, s: str) -> str:
        if _inf_tok is None:
            return s
        return super()._strQ2B(s)


def is_chinese(s):
    if _inf_tok is not None:
        return _inf_tok.is_chinese(s)
    if not s:
        return False
    if isinstance(s, (list, tuple, set)):
        return any(is_chinese(x) for x in s)
    text = str(s)
    if not text:
        return False
    chinese = sum(1 for ch in text if "\u4e00" <= ch <= "\u9fff")
    return (chinese / len(text)) > 0.2


def is_number(s):
    if _inf_tok is not None:
        return _inf_tok.is_number(s)
    text = str(s).strip()
    return text.isdigit()


def is_alphabet(s):
    if _inf_tok is not None:
        return _inf_tok.is_alphabet(s)
    text = str(s).strip()
    return text.isalpha()


def naive_qie(txt):
    if _inf_tok is not None:
        return _inf_tok.naive_qie(txt)
    return _normalize_vi_text(str(txt)).split()


tokenizer = RagTokenizer()
tokenize = tokenizer.tokenize
fine_grained_tokenize = tokenizer.fine_grained_tokenize
tag = tokenizer.tag
freq = tokenizer.freq
tradi2simp = tokenizer._tradi2simp
strQ2B = tokenizer._strQ2B
