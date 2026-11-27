#!/usr/bin/env bash
# =============================================================================
# scoringm04.sh  -  m04 (book.h / bookGroup.h / main.cpp) 자동채점, 100점 만점
#
# 사용법
#   bash scoringm04.sh               # 전체 채점, 마지막 줄에 SCORE=NN 출력
#   bash scoringm04.sh 12            # 12번 항목만 채점 (만점이면 exit 0, 아니면 exit 1)
#   SCORE_DIR=경로 bash scoringm04.sh  # 다른 디렉터리를 채점
#
# 필요: bash 4+, perl, g++
# 방식: 주석을 제거하고 문자열 리터럴 내용을 비운 뒤 정규식으로 구조를 검사합니다.
#       (주석 안에 정답을 적어서 점수를 받는 경우를 막기 위함)
#
# [파일 미분리 지원]  배점은 그대로(100점)
#   book.h / bookGroup.h 에 class 정의가 없고 main.cpp 안(namespace 안)에
#   class book / class bookGroup 이 있으면, 그 클래스를 main.cpp 에서 찾아 같은 항목으로 채점합니다.
#   - 파일을 분리하지 않은 것에 대한 감점 (기본값): 아래 항목은 0점 처리됩니다.
#       book.h 파일 존재(3) + 헤더가드(3), bookGroup.h 파일 존재(2) + 헤더가드(2),
#       main.cpp 의 #include "bookGroup.h"(2)   -> 둘 다 main.cpp 안에 있으면 최대 12점 감점
#     (INLINE_CREDIT=1 bash scoringm04.sh 로 실행하면 감점 없이 인정)
#   - main.cpp 항목(객체/포인터/addBook/print/delete) : 클래스 정의를 뺀 main() 본문만 검사
#   book 과 bookGroup 은 각각 따로 판단하므로 한쪽만 분리한 경우도 채점됩니다.
# =============================================================================

ONLY="${1:-}"
INLINE_CREDIT="${INLINE_CREDIT:-0}"   # 0: 파일을 분리하지 않으면 파일/헤더가드/include 항목 감점, 1: 감점 없이 인정
if [[ -n "${SCORE_DIR:-}" ]]; then cd "$SCORE_DIR" || exit 2; fi

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

# 이름+학번 namespace 판별 규칙: 영문으로 시작, 숫자 4자리 이상 포함 (예: hong20241234)
NS_RE='^[A-Za-z_][A-Za-z0-9_]*[0-9]{4,}[A-Za-z0-9_]*$'

# ----------------------------- 채점 도구 함수 --------------------------------
IDX=0; SCORE=0; TOTAL_MAX=0
declare -a E M ITEMLINE LINES

section() { LINES+=("" "$1"); }

award() { # 얻은점수 만점 설명
  IDX=$((IDX+1)); E[$IDX]=$1; M[$IDX]=$2
  SCORE=$((SCORE+$1)); TOTAL_MAX=$((TOTAL_MAX+$2))
  local mark="FAIL"; [[ $1 -eq $2 ]] && mark="PASS"
  ITEMLINE[$IDX]=$(printf '[%2d] [%s] (%2d/%2d) %s' "$IDX" "$mark" "$1" "$2" "$3")
  LINES+=("${ITEMLINE[$IDX]}")
}

chk() { # 만점 설명 명령...
  local m=$1 d=$2; shift 2
  if "$@" >/dev/null 2>&1; then award "$m" "$m" "$d"; else award 0 "$m" "$d"; fi
}

# 문자열($1)이 정규식($2)과 일치하는가 (여러 줄 대상, ^ 는 줄 시작)
rxs() { S="$1" RX="$2" perl -e 'exit((($ENV{S}//"") =~ /$ENV{RX}/m) ? 0 : 1)'; }

# 함수 전체(헤더+본문) 추출: $1=소스문자열, $2=헤더 정규식(괄호 포함). 첫 번째 정의만 출력
fn_text() {
  S="$1" FNH="$2" perl -e '
    $s = $ENV{S} // "";
    print $& if $s =~ /$ENV{FNH}\s*(?:const\s*)?(?:noexcept\s*)?(?<b>\{(?:[^{}]++|(?&b))*\})/;'
}

# bookGroup 생성자 추출 (초기화 리스트 포함)
ctor_text() {
  S="$1" perl -e '
    $s = $ENV{S} // "";
    print $& if $s =~ /\bbookGroup\s*\([^)]*\)\s*(?::\s*(?:\w+\s*(?:\([^()]*\)|\{[^{}]*\})\s*,?\s*)+)?(?<b>\{(?:[^{}]++|(?&b))*\})/;'
}

# 지정한 class($2)를 포함하는 (std 제외) namespace 의 이름/중괄호 본문($3 = name|body)
# 그 class 를 포함한 namespace 가 없으면 첫 번째 (std 제외) namespace 로 대체
ns_pick() {
  S="$1" CLS="$2" MODE="$3" perl -e '
    $s = $ENV{S} // ""; $c = $ENV{CLS}; $first = undef;
    while ($s =~ /\bnamespace\s+(?!std\b)([A-Za-z_]\w*)\s*(?<b>\{(?:[^{}]++|(?&b))*\})/g) {
      my ($n, $b) = ($1, $+{b});
      $first //= [$n, $b];
      if ($b =~ /\bclass\s+$c\b/) { print(($ENV{MODE} eq "name") ? $n : $b); exit 0 }
    }
    print(($ENV{MODE} eq "name") ? $first->[0] : $first->[1]) if $first;'
}
ns_valid() { [[ $1 =~ $NS_RE ]]; }

# main() 함수 (문자열/문자 리터럴 안의 중괄호는 무시)
MAIN_RX='\bint\s+main\s*\([^)]*\)\s*(?<b>\{(?:[^{}"\x27]++|"(?:\\.|[^"\\])*"|\x27(?:\\.|[^\x27\\])*\x27|(?&b))*\})'
main_text() { S="$1" MAIN_RX="$MAIN_RX" perl -e '$s=$ENV{S}//""; print $+{b} if $s=~/$ENV{MAIN_RX}/'; }  # main 본문
drop_main() { S="$1" MAIN_RX="$MAIN_RX" perl -e '$s=$ENV{S}//""; $s=~s/$ENV{MAIN_RX}/ /; print $s'; }    # main 을 뺀 나머지
# class($2) 정의 전체를 제거 (그 class 의 멤버함수가 다른 class 검사에 섞이는 것을 막기 위함)
drop_class() {
  S="$1" CLS="$2" perl -e '
    $s = $ENV{S} // ""; $c = $ENV{CLS};
    $s =~ s/\bclass\s+$c\b[^{};]*(?<b>\{(?:[^{}]++|(?&b))*\})/ /;
    print $s;'
}

# 주석 제거 / 문자열 리터럴 비우기
strip_comments() {
  perl -0777 -pe 's{("(?:\\.|[^"\\\n])*")|(\x27(?:\\.|[^\x27\\\n])*\x27)|//[^\n]*|/\*.*?\*/}{defined $1 ? $1 : defined $2 ? $2 : " "}gse'
}
blank_strings() {
  perl -0777 -pe 's{"(?:\\.|[^"\\\n])*"}{""}g; s{\x27(?:\\.|[^\x27\\\n])*\x27}{\x27\x27}g'
}

# 파일 찾기: 현재 폴더 우선, 없으면 하위 3단계까지
locate() {
  if [[ -f "./$1" ]]; then echo "./$1"; else
    find . -maxdepth 3 -type f -name "$1" -not -path './.git/*' -not -path './node_modules/*' 2>/dev/null | head -n1
  fi
}

load() { # 경로 -> 주석제거본(nc) 출력
  if [[ -n "$1" && -f "$1" ]]; then tr -d '\r' < "$1" | strip_comments; fi
}

# ------------------------------ 파일 읽기 -----------------------------------
BOOK_PATH=$(locate book.h)
GROUP_PATH=$(locate bookGroup.h)
MAIN_PATH=$(locate main.cpp)

BNC=$(load "$BOOK_PATH");  BS=$(printf '%s' "$BNC" | blank_strings)
GNC=$(load "$GROUP_PATH"); GS=$(printf '%s' "$GNC" | blank_strings)
MNC=$(load "$MAIN_PATH");  MS=$(printf '%s' "$MNC" | blank_strings)

# --- 파일 미분리 처리 -----------------------------------------------------------
# book.h / bookGroup.h 에 class 정의가 없고 main.cpp 안에 있으면, main.cpp 에서 그 class 를 찾아 대신 채점
BOOK_INLINE=0; GROUP_INLINE=0
if [[ -n "$MAIN_PATH" ]]; then
  MNC_X=$(drop_main "$MNC")                              # main() 을 뺀 main.cpp (include/namespace/class 정의 부분)
  MS_X=$(printf '%s' "$MNC_X" | blank_strings)
  if ! rxs "$BS" '\bclass\s+book\b' && rxs "$MS_X" '\bclass\s+book\b'; then
    BOOK_INLINE=1;  BNC="$MNC_X"; BS=$(drop_class "$MS_X" bookGroup)
  fi
  if ! rxs "$GS" '\bclass\s+bookGroup\b' && rxs "$MS_X" '\bclass\s+bookGroup\b'; then
    GROUP_INLINE=1; GNC="$MNC_X"; GS=$(drop_class "$MS_X" book)
  fi
fi

# main.cpp 항목(객체/포인터/호출)을 검사할 범위: 클래스를 main.cpp 안에 정의했다면 main() 본문만, 아니면 기존처럼 파일 전체
MTNC="$MNC"; MT="$MS"
if (( BOOK_INLINE || GROUP_INLINE )); then
  _m=$(main_text "$MNC")
  if [[ -n "$_m" ]]; then MTNC="$_m"; MT=$(printf '%s' "$_m" | blank_strings); fi
fi

GUARD_RX='(?:^\s*#\s*pragma\s+once\b|^\s*#\s*ifndef\s+(\w+)[ \t]*\n\s*#\s*define\s+\1\b[\s\S]*^\s*#\s*endif)'
NAMEN='(?:n|numOfBook)'
MAXN='(?:max|maxBook|100)'

# "n >= max" 와 논리적으로 동등한 조건식들 (괄호/공백/좌우 순서 변형 허용)
#   n >= max | max <= n | n > max-1 | (n > max) || (n == max) | (n == max) || (n > max) ...
_PO='\(*\s*'; _PC='\s*\)*'
_GE="$_PO$NAMEN"'\s*>=\s*'"$MAXN$_PC"
_LE="$_PO$MAXN"'\s*<=\s*'"$NAMEN$_PC"
_GT="(?:$_PO$NAMEN"'\s*>\s*'"$MAXN$_PC|$_PO$MAXN"'\s*<\s*'"$NAMEN$_PC)"
_EQ="(?:$_PO$NAMEN"'\s*==\s*'"$MAXN$_PC|$_PO$MAXN"'\s*==\s*'"$NAMEN$_PC)"
_GM1="$_PO$NAMEN"'\s*>\s*(?:max|maxBook)\s*-\s*1'"$_PC"
FULL_COND="(?:$_GE|$_LE|$_GM1|$_GT"'\s*\|\|\s*'"$_EQ|$_EQ"'\s*\|\|\s*'"$_GT)"

# =============================================================================
# 1. book.h (37점)
# =============================================================================
if (( BOOK_INLINE )); then section "[book.h] 37점   (book.h 로 분리하지 않음: main.cpp 안의 class book 을 채점, 파일 항목 감점)"
else section "[book.h] 37점"; fi
BOOK_NS=$(ns_pick "$BS" book name); BOOK_NS_BODY=$(ns_pick "$BS" book body)

book_exists() { if (( BOOK_INLINE )); then (( INLINE_CREDIT )); else [[ -n "$BOOK_PATH" ]]; fi; }
if (( BOOK_INLINE )); then chk 3 "book.h 파일 존재 (분리하지 않고 main.cpp 안에 정의 -> 감점)" book_exists
else chk 3 "book.h 파일 존재" book_exists; fi
if (( BOOK_INLINE )); then
  if (( INLINE_CREDIT )); then award 3 3 "헤더가드 (main.cpp 안에 정의 -> 해당 없음, 인정)"
  else award 0 3 "헤더가드 (book.h 로 분리하지 않음 -> 감점)"; fi
else chk 3 "헤더가드 (#pragma once 또는 #ifndef/#define/#endif)" rxs "$BNC" "$GUARD_RX"; fi
chk 2 "#include <iostream>"                                 rxs "$BNC" '^\s*#\s*include\s*<iostream>'
chk 2 "#include <string>"                                   rxs "$BNC" '^\s*#\s*include\s*<string>'
chk 2 "namespace 이름이 이름+학번 형태"                      ns_valid "$BOOK_NS"
chk 3 "namespace 안에 class book 정의"                       rxs "$BOOK_NS_BODY" '\bclass\s+book\b'

IFBRACE='\bif\s*(?<p>\((?:[^()]++|(?&p))*\))\s*\{[^{}]*\b(?:exit|abort)\s*\([^)]*\)\s*;[^{}]*\}'
TID=$(fn_text "$BS" '\btestID\s*\(\s*\)')
TPR=$(fn_text "$BS" '\btestPrice\s*\(\s*\)')
chk 3 "testID: if 뒤에 {} 로 묶고 그 안에서 exit"           rxs "$TID" "$IFBRACE"
chk 3 "testPrice: if 뒤에 {} 로 묶고 그 안에서 exit"        rxs "$TPR" "$IFBRACE"

PRE=$(fn_text "$BS" '\boperator\s*\+\+\s*\(\s*\)')
PRE_REF=$(fn_text "$BS" '\bbook\s*&\s*operator\s*\+\+\s*\(\s*\)')
chk 3 "전위 ++ 의 리턴형이 book&"                           test -n "$PRE_REF"
chk 3 "전위 ++ 에서 this 사용"                              rxs "$PRE" '\bthis\b'

POST=$(fn_text "$BS" '\boperator\s*\+\+\s*\(\s*int\s*\w*\s*\)')
POST_VAL=$(fn_text "$BS" '\bbook\s+operator\s*\+\+\s*\(\s*int\s*\w*\s*\)')
chk 2 "후위 ++ 에서 this 사용"                              rxs "$POST" '\bthis\b'
chk 2 "후위 ++ 는 값(book)으로 리턴 (참조 아님)"             test -n "$POST_VAL"

PLUS=$(fn_text "$BS" '\boperator\s*\+=\s*\(\s*(?:const\s+)?int\b[^)]*\)')
PLUS_REF=$(fn_text "$BS" '\bbook\s*&\s*operator\s*\+=\s*\(\s*(?:const\s+)?int\b[^)]*\)')
chk 2 "+= 정의 (매개변수 int)"                              test -n "$PLUS"
chk 2 "+= 의 리턴형이 book&"                                test -n "$PLUS_REF"
chk 2 "+= 에서 this 사용"                                   rxs "$PLUS" '\bthis\b'

# =============================================================================
# 2. bookGroup.h (37점)
# =============================================================================
if (( GROUP_INLINE )); then section "[bookGroup.h] 37점   (bookGroup.h 로 분리하지 않음: main.cpp 안의 class bookGroup 을 채점, 파일 항목 감점)"
else section "[bookGroup.h] 37점"; fi
GRP_NS=$(ns_pick "$GS" bookGroup name); GRP_NS_BODY=$(ns_pick "$GS" bookGroup body)

group_exists() { if (( GROUP_INLINE )); then (( INLINE_CREDIT )); else [[ -n "$GROUP_PATH" ]]; fi; }
if (( GROUP_INLINE )); then chk 2 "bookGroup.h 파일 존재 (분리하지 않고 main.cpp 안에 정의 -> 감점)" group_exists
else chk 2 "bookGroup.h 파일 존재" group_exists; fi
if (( GROUP_INLINE )); then
  if (( INLINE_CREDIT )); then award 2 2 "헤더가드 (main.cpp 안에 정의 -> 해당 없음, 인정)"
  else award 0 2 "헤더가드 (bookGroup.h 로 분리하지 않음 -> 감점)"; fi
else chk 2 "헤더가드 (#pragma once 또는 #ifndef/#define/#endif)" rxs "$GNC" "$GUARD_RX"; fi
# 상수 = 100 선언: 이름이 max/maxBook 이면 3점, 다른 이름이면 1점 감점(2점), 선언 없으면 0점
if rxs "$GS" '\b(?:const|constexpr)\b[^;{}()]*\b(?:max|maxBook)\s*(?:=\s*100|\{\s*100\s*\})\s*;'; then
  award 3 3 "상수 max(maxBook) = 100 선언"
elif rxs "$GS" '\b(?:const|constexpr)\b[^;{}()]*\b[A-Za-z_]\w*\s*(?:=\s*100|\{\s*100\s*\})\s*;'; then
  award 2 3 "상수 max(maxBook) = 100 선언 (max 를 다른 이름으로 선언 -> 1점 감점)"
else
  award 0 3 "상수 max(maxBook) = 100 선언"
fi
chk 2 "namespace 이름이 이름+학번 형태"                       ns_valid "$GRP_NS"
chk 2 "namespace 안에 class bookGroup 정의"                   rxs "$GRP_NS_BODY" '\bclass\s+bookGroup\b'
chk 2 "멤버: std::string groupName"                           rxs "$GS" '\bstd::string\s+groupName\b'
chk 2 "멤버: std::array<book, max> bookList"                  rxs "$GS" "\\bstd::array\\s*<\\s*(?:\\w+::)*book\\s*,\\s*$MAXN\\s*>\\s*bookList\\b"
chk 2 "멤버: int n(numOfBook)"                                rxs "$GS" "\\bint\\s+$NAMEN\\b"

CTOR=$(ctor_text "$GS")
chk 1 "생성자: 매개변수 1개 (string)"                         rxs "$GS" '\bbookGroup\s*\(\s*(?:const\s+)?(?:std::)?string\b[^,()]*\)\s*[:{]'
# groupName 초기화: 생성자가 정상(매개변수로 초기화)이면 2점, 생성자를 잘못 만들었어도 groupName{} 등 초기화가 있으면 1점
if rxs "$CTOR" '\bgroupName\s*(?:[\({]\s*\w+\s*[\)}]|=\s*\w+)'; then
  award 2 2 "생성자: groupName 초기화"
elif rxs "$CTOR" '\bgroupName\s*(?:[\({][^)}]*[\)}]|=\s*[^;]+;)' \
  || rxs "$GS" '[:,]\s*groupName\s*[\({]' \
  || rxs "$GS" '\bstring\s+groupName\s*(?:\{|=)'; then
  award 1 2 "생성자: groupName 초기화 (생성자가 올바르지 않으나 groupName{} 등 초기화는 있음 -> 1점)"
else
  award 0 2 "생성자: groupName 초기화"
fi
if rxs "$CTOR" "\\b$NAMEN\\s*(?:[\\({]\\s*0\\s*[\\)}]|=\\s*0\\b)" \
   || rxs "$GS" "\\bint\\s+$NAMEN\\s*(?:=\\s*0|\\{\\s*0?\\s*\\})\\s*;"; then
  award 2 2 "생성자: n(numOfBook)을 0으로 초기화"
else
  award 0 2 "생성자: n(numOfBook)을 0으로 초기화"
fi

ADD=$(fn_text "$GS" '\baddBook\s*\([^)]*\)')
chk 1 "addBook: 매개변수 const book&"                         rxs "$ADD" '\baddBook\s*\(\s*const\s+(?:\w+::)*book\s*&\s*\w*\s*\)'
chk 2 "addBook: n >= max 이면 프로그램 종료"                  rxs "$ADD" "\\bif\\s*\\(\\s*$FULL_COND\\s*\\)\\s*\\{?[^{}]*?\\b(?:exit|abort|quick_exit|terminate)\\s*\\("
chk 2 "addBook: bookList[n] 에 매개변수 할당"                 rxs "$ADD" "\\baddBook\\s*\\(\\s*const\\s+(?:\\w+::)*book\\s*&\\s*(\\w+)\\s*\\)[\\s\\S]*?\\bbookList\\s*(?:\\[\\s*$NAMEN\\s*\\]|\\.at\\s*\\(\\s*$NAMEN\\s*\\))\\s*=\\s*\\1\\b"
chk 1 "addBook: n 을 1 증가"                                  rxs "$ADD" "(?:\\+\\+\\s*$NAMEN\\b|\\b$NAMEN\\s*\\+\\+|\\b$NAMEN\\s*\\+=\\s*1\\b|\\b$NAMEN\\s*=\\s*$NAMEN\\s*\\+\\s*1\\b)"

PR=$(fn_text "$GS" '\bprint\s*\(\s*\)')
chk 2 "print: const 멤버함수"                                 rxs "$GS" '\bprint\s*\(\s*\)\s*const\b'
print_name_ok() { rxs "$PR" '\bcout\b' && rxs "$PR" '\b(?:groupName|getGroupName)\b'; }
chk 1 "print: 표준스트림(cout)으로 groupName 출력"            print_name_ok
if rxs "$PR" "\\b(?:for|while)\\s*\\([^{}]*?(?:<|!=)\\s*$NAMEN\\b" && rxs "$PR" '\bbookList\b'; then
  award 2 2 "print: bookList 를 n 개만 출력 (for/while 이 n 까지)"
else
  award 0 2 "print: bookList 를 n 개만 출력 (for/while 이 n 까지)"
fi

chk 1 "getGroupName: 참조 리턴"                               rxs "$GS" '\bstring\s*&\s*getGroupName\s*\(\s*\)'
chk 1 "getGroupName: const 멤버함수"                          rxs "$GS" '\bgetGroupName\s*\(\s*\)\s*const\b'
SET=$(fn_text "$GS" '\bsetGroupName\s*\([^)]*\)')
chk 1 "setGroupName: 참조 매개변수"                           rxs "$GS" '\bsetGroupName\s*\(\s*(?:const\s+)?(?:std::)?string\s*&'
chk 1 "setGroupName: groupName 에 대입"                       rxs "$SET" '\bgroupName\s*(?:=\s*\w+|\.assign\b)'

# =============================================================================
# 3. main.cpp (17점)
# =============================================================================
section "[main.cpp] 17점"

# book 타입 선언문에서 쉼표(최상위)로 나뉜 선언자를 모두 인식하고, 초기화된 객체 이름만 출력
BOOK_OBJS=$(S="$MT" perl -e '
  $s = $ENV{S} // "";
  while ($s =~ /\b(?:\w+::)*book\s+([A-Za-z_][^;]*);/g) {
    my ($d, $depth, $cur, @parts) = ($1, 0, "");
    for my $c (split //, $d) {
      if    ($c =~ /[\(\{\[]/) { $depth++ }
      elsif ($c =~ /[\)\}\]]/) { $depth-- }
      if ($c eq "," && $depth == 0) { push @parts, $cur; $cur = "" } else { $cur .= $c }
    }
    push @parts, $cur;
    for (@parts) { print "$1\n" if /^\s*([A-Za-z_]\w*)\s*(?:\{|\(|=)/ }
  }')
N_OBJ=$(printf '%s' "$BOOK_OBJS" | grep -c .)
PTR=$(S="$MT" perl -e '$s=$ENV{S}//"";
  if($s=~/\b(?:\w+::)*bookGroup\s*\*\s*(\w+)/){print $1}
  elsif($s=~/\bauto\s*\*?\s*(\w+)\s*=\s*new\s+(?:\w+::)*bookGroup/){print $1}')

calls_of() { # 메서드명 -> 포인터를 통한 호출의 인자(한 줄에 하나)
  PTR="$PTR" S="$MT" METH="$1" perl -e '
    $s=$ENV{S}//""; $p=quotemeta($ENV{PTR}//""); $m=quotemeta($ENV{METH});
    exit 0 if $p eq "";
    while ($s =~ /(?:\b$p\s*->|\(\s*\*\s*$p\s*\)\s*\.)\s*$m\s*\(\s*([^()]*?)\s*\)/g) { print "$1\n" }'
}
mapfile -t ADD_ARGS < <(calls_of addBook)

args_ok() { # 인식된 book 객체가 1개 이상이고, 전부 addBook 인자로 쓰였는가
  local o; [[ -n "$BOOK_OBJS" ]] || return 1
  while IFS= read -r o; do
    printf '%s\n' "${ADD_ARGS[@]}" | grep -qxF -- "$o" || return 1
  done <<<"$BOOK_OBJS"
  return 0
}
print_called() { calls_of print | grep -qx ''; }
delete_ok() { [[ -n "$PTR" ]] && rxs "$MT" "\\bdelete\\s*\\(?\\s*$PTR\\s*\\)?\\s*;"; }

group_inc_ok() { if (( GROUP_INLINE )); then (( INLINE_CREDIT )); else rxs "$MNC" '^\s*#\s*include\s*"bookGroup\.h"'; fi; }
if (( GROUP_INLINE )); then chk 2 "#include \"bookGroup.h\" (bookGroup.h 로 분리하지 않음 -> 감점)" group_inc_ok
else chk 2 "#include \"bookGroup.h\"" group_inc_ok; fi
# int main() 이면 2점, int 없이 main() 만 있으면 1점
if rxs "$MS" '\bint\s+main\s*\('; then
  award 2 2 "main 함수 존재 (int main)"
elif rxs "$MS" '\bmain\s*\('; then
  award 1 2 "main 함수 존재 (int 없이 main() 만 -> 1점)"
else
  award 0 2 "main 함수 존재 (int main)"
fi
obj_ge() { (( N_OBJ >= $1 )); }
chk 1 "book 객체 1번째 선언 및 초기화 (발견: ${N_OBJ}개)" obj_ge 1
chk 1 "book 객체 2번째 선언 및 초기화"                   obj_ge 2
chk 1 "book 객체 3번째 선언 및 초기화"                   obj_ge 3
chk 1 "bookGroup 포인터 변수 선언"                           test -n "$PTR"
chk 1 "new bookGroup 으로 동적 할당"                         rxs "$MT" '\bnew\s+(?:\w+::)*bookGroup\s*[\(\{]'
chk 1 "new bookGroup(...) 에 초기값 전달"                    rxs "$MT" '\bnew\s+(?:\w+::)*bookGroup\s*[\(\{]\s*[^)}\s]'
chk 2 "포인터로 addBook 3회 이상 호출"                       test "${#ADD_ARGS[@]}" -ge 3
chk 1 "선언한 book 객체를 모두 addBook 에 전달 (${N_OBJ}개 중)" args_ok
chk 2 "포인터로 print 호출"                                  print_called
chk 2 "동적 할당 메모리 해제 (delete)"                       delete_ok

# =============================================================================
# 4. 컴파일 / 출력 (9점)
# =============================================================================
section "[컴파일/출력] 9점"
EXE="$WORK/a.out"; COMPILED=0
if [[ -n "$MAIN_PATH" ]]; then
  INC=()
  for f in "$BOOK_PATH" "$GROUP_PATH" "$MAIN_PATH"; do
    [[ -n "$f" ]] && INC+=("-I$(dirname "$f")")
  done
  timeout 60 g++ -std=c++17 -Wall "${INC[@]}" "$MAIN_PATH" -o "$EXE" >"$WORK/compile.log" 2>&1 && COMPILED=1
fi
chk 5 "컴파일 성공 (g++ -std=c++17)" test "$COMPILED" -eq 1
if (( ! COMPILED )) && [[ -s "$WORK/compile.log" ]]; then
  LINES+=("      └ 컴파일 오류(앞부분):" "$(head -n 12 "$WORK/compile.log" | sed 's/^/        /')")
fi

OUT=""; RC=1
if (( COMPILED )); then
  OUT=$(timeout 5 "$EXE" </dev/null 2>&1); RC=$?
fi

# main.cpp 에서 학생이 쓴 문자열(제목, 그룹명) 추출
LITS=$(S="$MTNC" perl -e '
  $s = $ENV{S} // "";
  while ($s =~ /\b(?:\w+::)*book\s+([A-Za-z_](?:"(?:\\.|[^"\\])*"|[^;"])*);/g) {
    my ($d, $depth, $cur, $q, @parts) = ($1, 0, "", 0);
    for my $c (split //, $d) {
      if ($c eq "\"") { $q = !$q }
      elsif (!$q) {
        if    ($c =~ /[\(\{\[]/) { $depth++ }
        elsif ($c =~ /[\)\}\]]/) { $depth-- }
        if ($c eq "," && $depth == 0) { push @parts, $cur; $cur = ""; next }
      }
      $cur .= $c;
    }
    push @parts, $cur;
    for (@parts) { print "T:$1\n" if /^\s*[A-Za-z_]\w*\s*[\(\{=].*?"((?:\\.|[^"\\])*)"/ }
  }
  print "G:$1\n" if $s =~ /\bnew\s+(?:\w+::)*bookGroup\s*[\(\{]\s*"((?:\\.|[^"\\])*)"/;')
GLIT=$(grep '^G:' <<<"$LITS" | head -n1 | sed 's/^G://')
mapfile -t TLIT < <(grep '^T:' <<<"$LITS" | sed 's/^T://')

ran_ok()    { (( COMPILED )) && [[ $RC -eq 0 && -n "$OUT" ]]; }
group_ok()  { (( COMPILED )) || return 1
              [[ -n "$OUT" ]] || return 1
              # 그룹명 리터럴의 \n \t \r 은 줄바꿈/공백이므로 그 기준으로 조각내어, 내용이 있는 조각이 모두 출력에 있으면 통과
              # (print 가 그룹명 뒤에 줄바꿈을 넣든 말든, 리터럴 안에 \n 이 있든 없든 무관)
              G="$GLIT" O="$OUT" perl -e '
                my ($g, $o) = ($ENV{G} // "", $ENV{O} // "");
                for my $seg (split /\\[ntr]/, $g) {
                  $seg =~ s/\\([\\"\x27])/$1/g;
                  $seg =~ s/^\s+|\s+$//g;
                  next if $seg eq "";
                  exit 1 if index($o, $seg) < 0;
                }
                exit 0;'; }
titles_ok() { (( COMPILED )) || return 1; (( ${#TLIT[@]} >= 3 )) || return 1
              local t; for t in "${TLIT[@]}"; do grep -qF -- "$t" <<<"$OUT" || return 1; done; }
format_ok() { (( COMPILED )) || return 1; [[ -n "$OUT" ]] || return 1
              ! grep -qi 'invalid' <<<"$OUT" || return 1
              # 줄바꿈 유무와 무관: 4줄 이상이거나, 그룹명 + 책 3권 제목이 모두 출력되면 통과
              (( $(wc -l <<<"$OUT") >= 4 )) || { group_ok && titles_ok; }; }

chk 1 "정상 실행 (종료코드 0, 출력 있음)"                    ran_ok
chk 1 "그룹명 출력"                                          group_ok
if (( COMPILED )) && ! group_ok; then   # 실패 원인 확인용
  LINES+=("      └ main.cpp 에서 찾은 그룹명 리터럴: [${GLIT:-없음}]" "      └ 실제 출력(앞부분):" "$(head -n 5 <<<"$OUT" | sed 's/^/        /')")
fi
chk 1 "book 3권의 제목이 모두 출력"                          titles_ok
chk 1 "오류 메시지 없이 그룹 + 책 3권 출력 (줄바꿈 무관)"         format_ok

# ------------------------------- 결과 출력 -----------------------------------
if [[ -n "$ONLY" ]]; then
  if [[ ! "$ONLY" =~ ^[0-9]+$ ]] || (( ONLY < 1 || ONLY > IDX )); then
    echo "항목 번호는 1~$IDX 사이여야 합니다."; exit 2
  fi
  echo "${ITEMLINE[$ONLY]}"
  [[ ${E[$ONLY]} -eq ${M[$ONLY]} ]]; exit $?
fi

echo "========== m04 자동채점 결과 =========="
printf '%s\n' "${LINES[@]}"
echo ""
echo "======================================="
echo "총점: $SCORE / $TOTAL_MAX"
echo "SCORE=$SCORE"
exit 0
