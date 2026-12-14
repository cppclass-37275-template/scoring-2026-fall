#!/usr/bin/env bash
# scoringf04.sh - 기말 book / eBook / usedBook 문제 자동채점 (100점 만점)
# 사용법: bash scoringf04.sh [학생 제출 폴더(기본 .)]            전체 채점(부분점수 포함)
#         ./scoringf04.sh iN_sM   N번 항목의 M번째 하위 조건이 충족이면 exit 0, 아니면 exit 1 (Classroom 테스트용)
#         ./scoringf04.sh --list  하위 조건 목록(키|배점|항목|설명)
# 필요: bash, grep(GNU), sed, perl, awk, g++(컴파일 점수용)
#
# 채점 방식: 주석을 제거하고 공백을 정리한 코드에서 항목별 하위 조건(정규식)을 검사해 부분점수를 부여합니다.
# 정규식 기반이라 매우 독특한 풍으로 쓴 정답은 놓칠 수 있으니, 낮은 점수는 한 번씩 눈으로 확인하세요.

DIR="."; SEL_I=""; SEL_S=""; LIST=0
while [ $# -gt 0 ]; do
  case "$1" in
    --list) LIST=1; shift;;                       # 하위 조건 목록: 키|배점|항목|설명
    i[0-9]*_s[0-9]*) SEL_I=${1#i}; SEL_I=${SEL_I%%_*}; SEL_S=${1##*_s}; shift;;  # 예: i12_s3
    *) DIR="$1"; shift;;
  esac
done
if [ -n "$SEL_I" ] || [ "$LIST" = 1 ]; then exec 3>&1 1>/dev/null; fi
IT_IDX=0
TOTAL=0
MAXSUM=0

# ---------- 도구 함수 ----------
T() { grep -Eq -- "$2" <<<"$1" && echo 1 || echo 0; }          # 정규식 일치 여부 1/0
C() { grep -oE -- "$2" <<<"$1" | wc -l; }                       # 일치 횟수

loc() {                                                          # 파일 찾기
  local f="$DIR/$1"
  if [ -f "$f" ]; then echo "$f"; return; fi
  find "$DIR" -maxdepth 3 -name "$1" -not -path '*/.git/*' 2>/dev/null | head -1
}

rd() {                                                           # 주석 제거 + 한 줄로 합치기
  if [ -n "$1" ] && [ -f "$1" ]; then
    perl -0777 -pe 's{/\*.*?\*/}{ }gs; s{//[^\n]*}{}g' "$1" | tr '\r\n\t' '   ' | sed -E 's/ +/ /g'
  fi
}

fbody() {                                                        # 함수(시그니처+본문) 추출: $1=코드 $2=함수명
  NAME="$2" perl -0777 -ne '
    my $n = quotemeta($ENV{NAME});
    if (/(?<![\w])$n\s*\([^)]*\)\s*(?:const)?\s*(?:override)?\s*(?::\s*(?:[\w:]+\s*(?:\{[^{}]*\}|\([^()]*\))\s*,?\s*)+)?(\{(?:[^{}]++|(?1))*\})/) { print $&; }
  ' <<<"$1"
}

IT_NAME=""; IT_M=0; IT_G=0; IT_N=""; SUB_IDX=0
begin() { IT_NAME="$1"; IT_M=$2; IT_G=0; IT_N=""; SUB_IDX=0; }
sub()   { # sub 배점 1|0 설명
  SUB_IDX=$((SUB_IDX+1))
  local cur=$((IT_IDX+1))
  if [ "$LIST" = 1 ]; then printf 'i%s_s%s|%s|%s|%s\n' "$cur" "$SUB_IDX" "$1" "$IT_NAME" "$3" >&3; fi
  if [ -n "$SEL_I" ] && [ "$cur" = "$SEL_I" ] && [ "$SUB_IDX" = "$SEL_S" ]; then
    echo "[$IT_NAME] $3" >&3; [ "$2" = 1 ] && exit 0 || exit 1
  fi
  if [ "$2" = 1 ]; then IT_G=$((IT_G+$1)); IT_N+="      O (+$1) $3"$'\n'
  else IT_N+="      X (-$1) $3"$'\n'; fi
}
end() {
  [ "$IT_G" -gt "$IT_M" ] && IT_G=$IT_M
  TOTAL=$((TOTAL+IT_G)); MAXSUM=$((MAXSUM+IT_M)); IT_IDX=$((IT_IDX+1))
  [ "$LIST" = 1 ] || [ -n "$SEL_I" ] && return
  printf "[%2d/%2d] %s\n%s" "$IT_G" "$IT_M" "$IT_NAME" "$IT_N"
}
section() { printf "\n======== %s ========\n" "$1"; }

# ---------- 파일 읽기 ----------
F_EXC=$(loc myException.h); F_BOOK=$(loc book.h); F_EBOOK=$(loc eBook.h)
F_USED=$(loc usedBook.h);   F_MAIN=$(loc main.cpp); F_INFO=$(loc bookInfo.txt)
EXC=$(rd "$F_EXC"); BK=$(rd "$F_BOOK"); EB=$(rd "$F_EBOOK"); UB=$(rd "$F_USED"); MC=$(rd "$F_MAIN")

echo "scoringf04 채점 시작 (폴더: $DIR)"
for f in myException.h book.h eBook.h usedBook.h main.cpp bookInfo.txt; do
  p=$(loc "$f"); [ -z "$p" ] && echo "  ! $f 파일 없음"
done

# ======================================================================
section "1. 네임스페이스 (5점)"
NSPAT='namespace +[A-Za-z]+[0-9]{7} *\{'
begin "각 헤더 파일의 namespace를 본인이름학번으로 변경 (파일당 1점)" 4
sub 1 "$(T "$EXC"  "$NSPAT")" "myException.h"
sub 1 "$(T "$BK"   "$NSPAT")" "book.h"
sub 1 "$(T "$EB"   "$NSPAT")" "eBook.h"
sub 1 "$(T "$UB"   "$NSPAT")" "usedBook.h"
end

NSLIST=$(printf '%s\n' "$EXC" "$BK" "$EB" "$UB" | grep -oE 'namespace +[A-Za-z]+[0-9]{7}' | sed -E 's/namespace +//' | sort -u)
[ "$(wc -w <<<"$NSLIST")" -gt 1 ] && echo "  [참고] 파일마다 네임스페이스 이름이 다릅니다: $(echo $NSLIST)"
ok=0
for ns in $NSLIST; do
  if [ "$(T "$MC" "using +namespace +$ns *;")" = 1 ] || [ "$(T "$MC" "$ns *::")" = 1 ]; then ok=1; fi
done
begin "main.cpp에서 using namespace 또는 이름학번:: 한정자 사용" 1
sub 1 "$ok" "using namespace 본인이름학번; 또는 본인이름학번::클래스"
end

# ======================================================================
section "2. usedBook.h (44점)"
begin "#pragma once" 1
sub 1 "$(T "$UB" '#pragma +once')" "#pragma once"
end

begin '#include "book.h"' 1
sub 1 "$(T "$UB" '#include *"book\.h"')" '#include "book.h"'
end

begin "네임스페이스 안에서 book을 public 상속" 3
sub 1 "$(T "$UB" 'class +usedBook')" "class usedBook 정의"
sub 1 "$(T "$UB" 'class +usedBook *: *public +([A-Za-z0-9_]+::)?book *\{')" "public 상속 (: public book)"
sub 1 "$(T "$UB" 'namespace +[A-Za-z0-9_]+ *\{.*class +usedBook')" "namespace 안에 class 정의"
end

# private 영역(= public:~다음 접근지정자 제외) 에서 grade 찾기
UB_NOPUB=$(perl -0777 -pe 's/public\s*:.*?(?=(?:private|protected)\s*:|\z)//gs' <<<"$UB")
begin "private char grade" 2
sub 1 "$(T "$UB" 'char +grade *(;|\{|=)')" "char grade 멤버 선언"
sub 1 "$(T "$UB_NOPUB" 'char +grade *(;|\{|=)')" "public 영역이 아닌 곳(private)에 선언"
end

TGB=$(fbody "$UB" testGrade)
begin "testGrade: 'A','B','C'가 아니면 myException{\"Invalid grade\"} throw" 5
sub 1 "$([ -n "$TGB" ] && echo 1 || echo 0)" "testGrade 함수 정의"
sub 1 "$( [ "$(T "$TGB" "'A'")" = 1 ] && [ "$(T "$TGB" "'B'")" = 1 ] && [ "$(T "$TGB" "'C'")" = 1 ] && echo 1 || echo 0)" "'A','B','C' 모두 사용"
if [ "$(C "$TGB" '!=')" -ge 3 ] && [ "$(C "$TGB" '&&')" -ge 2 ]; then L=1
elif [ "$(T "$TGB" '!\(.*==.*\|\|.*==.*\|\|.*==')" = 1 ]; then L=1
elif [ "$(T "$TGB" 'switch')" = 1 ] && [ "$(T "$TGB" 'default')" = 1 ]; then L=1
else L=0; fi
sub 1 "$L" "A,B,C가 아닐 때를 올바른 논리로 판별 (!= 와 && 등)"
sub 1 "$(T "$TGB" 'throw +([A-Za-z0-9_]+::)?myException *[\{\(]')" "throw myException{...}"
sub 1 "$(T "$TGB" '"Invalid grade')" "메시지 \"Invalid grade\""
end

begin "public 접근지정자" 1
sub 1 "$(T "$UB" 'public *:')" "public:"
end

CT=$(fbody "$UB" usedBook)
PL=$(sed -E 's/^[^(]*\(([^)]*)\).*/\1/' <<<"$CT")
NP=0; [ -n "$(tr -d ' ' <<<"$PL")" ] && NP=$(( $(tr -cd ',' <<<"$PL" | wc -c) + 1 ))
ND=$(tr -cd '=' <<<"$PL" | wc -c)
begin "생성자: book{t,d,p} 호출, 모든 멤버 초기화, 기본값, testGrade() 호출" 6
sub 1 "$([ "$NP" -ge 4 ] && echo 1 || echo 0)" "매개변수 4개(title,id,price,grade)"
sub 2 "$(T "$CT" 'book *[\{\(] *\w+ *, *\w+ *, *\w+ *[\}\)]')" "부모 생성자 book{t,d,p} 호출"
sub 1 "$(T "$CT" 'grade *[\{\(] *[A-Za-z_0-9'"'"']+ *[\}\)]|grade *= *[A-Za-z_0-9'"'"']+')" "grade 초기화"
sub 1 "$([ "$ND" -ge 4 ] && echo 1 || echo 0)" "모든 매개변수에 기본값 설정"
sub 1 "$(T "$CT" 'testGrade *\( *\)')" "testGrade() 호출"
end

GGB=$(fbody "$UB" getGrade)
begin "getGrade const 멤버" 3
sub 1 "$(T "$UB" '(const +)?char *&? *getGrade *\( *\) *const')" "getGrade() const 시그니처"
sub 1 "$(T "$UB" '(const +)?char *&? *getGrade')" "반환형 char"
sub 1 "$(T "$GGB" 'return +(this *-> *)?grade *;')" "return grade;"
end

SGB=$(fbody "$UB" setGrade)
begin "setGrade (testGrade 호출 포함)" 3
sub 1 "$(T "$UB" 'setGrade *\( *(const +)?char *&? *\w* *\)')" "setGrade(char) 정의"
sub 1 "$(T "$SGB" 'grade *= *\w+')" "grade에 값 대입"
sub 1 "$(T "$SGB" 'testGrade *\( *\)')" "testGrade() 호출"
end

GPB=$(fbody "$UB" getPrice)
begin "getPrice 오버라이딩 (A 90% / B 80% / C 70%)" 5
sub 1 "$(T "$UB" 'int +getPrice *\( *\) *const')" "int getPrice() const"
sub 1 "$(T "$UB" 'getPrice *\( *\) *const *override|virtual +int +getPrice')" "override(또는 virtual) 표시"
sub 1 "$(T "$GPB" "0\.9|\b90\b|9 */ *10")" "'A' -> 90%"
sub 1 "$(T "$GPB" "0\.8|\b80\b|8 */ *10")" "'B' -> 80%"
sub 1 "$(T "$GPB" "0\.7|\b70\b|7 */ *10")" "'C' -> 70%"
end

PB=$(fbody "$UB" print)
begin "print 오버라이딩 (부모 멤버 사용, grade 출력, const)" 6
sub 1 "$(T "$UB" 'print *\([^)]*\) *const')" "print(...) const"
sub 1 "$(T "$UB" 'print *\( *std::ostream *& *\w* *= *std::cout *\)')" "std::ostream& os = std::cout 매개변수"
sub 1 "$(T "$PB" '\btitle\b.*\bid\b|book *:: *print *\(')" "부모 멤버(title, id) 또는 book::print 사용"
sub 1 "$(T "$PB" 'getPrice *\( *\)')" "가격을 getPrice()로 출력"
sub 1 "$(T "$PB" '<< *(this *-> *)?grade|<< *getGrade *\( *\)')" "grade 출력"
sub 1 "$(T "$PB" '\w+ *<<')" "출력 스트림(os <<) 사용"
end

OB=$(fbody "$UB" 'operator>>')
begin "operator>> (static_cast<book&>로 부모 입력 후 grade 입력, testGrade)" 8
sub 1 "$(T "$UB" '(friend +)?std::istream *& *operator>>')" "std::istream& operator>> 정의"
sub 1 "$(T "$UB" 'operator>> *\( *std::istream *& *\w+ *, *usedBook *& *\w+ *\)')" "매개변수 (std::istream&, usedBook&)"
sub 1 "$(T "$OB" 'static_cast *< *(const +)?([A-Za-z0-9_]+::)?book *& *> *\( *\w+ *\)')" "static_cast<book&>"
sub 1 "$(T "$OB" '\w+ *>> *static_cast *<')" "부모 부분을 스트림으로 입력 (is >> static_cast<book&>(u))"
sub 2 "$(T "$OB" '\w+ *>> *\w+ *\. *grade')" "grade 입력 (is >> u.grade)"
sub 1 "$(T "$OB" '\w+ *\. *(testGrade|setGrade) *\(')" "testGrade 호출"
sub 1 "$(T "$OB" 'return +\w+ *;')" "return is;"
end

# ======================================================================
section "3. bookInfo.txt (5점)"
LINES=0; BLANK=0
if [ -n "$F_INFO" ]; then
  LINES=$(tr -d '\r' <"$F_INFO" | grep -c '')
  BLANK=$(tr -d '\r' <"$F_INFO" | grep -c '^[[:space:]]*$')
fi
THREE=0; [ "$LINES" -eq 3 ] && [ "$BLANK" -eq 0 ] && THREE=1
[ "$THREE" = 0 ] && [ -n "$F_INFO" ] && echo "  [참고] 빈 줄 없이 정확히 3줄이어야 하는데 $LINES 줄(빈 줄 $BLANK)입니다 -> 아래 형식 점수는 0 처리"

awkline() { # $1=줄번호 $2=awk 조건 -> 1/0
  [ -n "$F_INFO" ] && tr -d '\r' <"$F_INFO" | awk -v n="$1" "NR==n{ok=($2)} END{print ok+0}" || echo 0
}
RANGE='$2~/^[0-9]+$/ && $3~/^[0-9]+$/ && $2>=1 && $2<=1000 && $3>=0 && $3<=50000'
begin "book형 데이터 (제목 id 가격)" 1
sub 1 "$([ $THREE = 1 ] && awkline 1 "NF==3 && $RANGE" || echo 0)" "1번째 줄: 제목 id(1~1000) 가격(0~50000)"
end
begin "eBook형 데이터 (제목 id 가격 할인율)" 2
sub 1 "$([ $THREE = 1 ] && awkline 2 'NF==4 && $4~/^[0-9]+$/ && $4>=0 && $4<=100' || echo 0)" "2번째 줄: 4개 필드, 4번째가 0~100 정수"
sub 1 "$([ $THREE = 1 ] && awkline 2 "NF==4 && $RANGE" || echo 0)" "2번째 줄: id, 가격 범위 적절"
end
begin "usedBook형 데이터 (제목 id 가격 등급)" 2
sub 1 "$([ $THREE = 1 ] && awkline 3 'NF==4 && $4~/^[ABC]$/' || echo 0)" "3번째 줄: 4개 필드, 4번째가 A/B/C"
sub 1 "$([ $THREE = 1 ] && awkline 3 "NF==4 && $RANGE" || echo 0)" "3번째 줄: id, 가격 범위 적절"
end

# ======================================================================
section "4. main.cpp (42점)"
begin "필요한 헤더 포함" 6
sub 1 "$(T "$MC" '#include *<fstream>')"   "<fstream>"
sub 1 "$(T "$MC" '#include *<sstream>')"   "<sstream>"
sub 1 "$(T "$MC" '#include *<vector>')"    "<vector>"
sub 1 "$(T "$MC" '#include *<memory>')"    "<memory>"
sub 1 "$(T "$MC" '#include *"eBook\.h"')"  '"eBook.h"'
sub 1 "$(T "$MC" '#include *"usedBook\.h"')" '"usedBook.h"'
end

begin "try" 1
sub 1 "$(T "$MC" '\btry *\{')" "try 구문"
end
begin "catch" 1
sub 1 "$(T "$MC" '\bcatch *\(')" "catch 구문"
end

begin "std::vector<std::unique_ptr<book>> 선언" 3
sub 1 "$(T "$MC" '(std::)?vector *<')" "vector 사용"
sub 1 "$(T "$MC" '(std::)?unique_ptr *<')" "unique_ptr 사용"
sub 1 "$(T "$MC" '(std::)?vector *< *(std::)?unique_ptr *< *([A-Za-z0-9_]+::)?book *> *> *\w+')" "vector<unique_ptr<book>> 변수 선언"
end

begin "파일 연결, 실패 확인, myException{\"File open failed\"} throw" 8
sub 1 "$(T "$MC" '(std::)?ifstream +\w+')" "입력파일스트림(ifstream) 선언"
CONN=$(T "$MC" '(ifstream +\w+ *[\{\(] *"bookInfo\.txt"|\.open *\( *"bookInfo\.txt")')
sub 1 "$(T "$MC" '"bookInfo\.txt"')" "\"bookInfo.txt\" 파일명 사용"
sub 1 "$CONN" "파일 연결 (생성자 또는 open)"
sub 1 "$(T "$MC" 'is_open *\( *\)|\.fail *\( *\)|if *\( *! *\w+ *\)|\.good *\( *\)|\.bad *\( *\)')" "연결 성공 여부 확인 조건"
sub 1 "$(T "$MC" 'if *\([^)]*\) *\{? *throw')" "실패 시 throw (if 안에서)"
sub 1 "$(T "$MC" 'throw +([A-Za-z0-9_]+::)?myException *[\{\(]')" "throw myException{...}"
sub 1 "$(T "$MC" '"[^"]*[Ff]ile open')" "메시지에 File open 포함 (1점)"
sub 1 "$(T "$MC" '"File open failed')" "메시지 \"File open failed\" 정확히 (1점)"
end

GL=$(grep -oE 'getline *\( *\w+ *, *\w+' <<<"$MC" | head -1)
FV=$(sed -E 's/.*getline *\( *(\w+) *,.*/\1/' <<<"$GL"); LV=$(sed -E 's/.*, *(\w+)$/\1/' <<<"$GL")
[ -z "$GL" ] && FV="@@" && LV="@@"
begin "파일 끝까지 std::getline으로 한 줄씩 읽기" 4
sub 1 "$(T "$MC" '(std::)?getline *\(')" "getline 사용"
sub 1 "$(T "$MC" 'while *\( *(std::)?getline *\(|while *\( *! *\w+ *\. *eof *\( *\)|while *\( *\w+ *\. *good|for *\( *; *(std::)?getline')" "반복문으로 파일 끝까지 읽기"
sub 1 "$(T "$MC" "ifstream +([^;()]*, *)?$FV\b")" "getline의 스트림 인자가 선언한 ifstream"
sub 1 "$(T "$MC" "string +([^;()]*, *)?$LV\b")" "읽은 줄을 저장할 std::string 변수"
end

begin "줄을 std::stringstream으로 처리" 3
sub 1 "$(T "$MC" '(std::)?stringstream +\w+')" "stringstream 선언"
sub 1 "$(T "$MC" "stringstream +\w+ *[\{\(] *$LV *[\}\)]|\w+ *<< *$LV\b|\.str *\( *$LV *\)")" "읽은 줄을 stringstream에 넣기"
sub 1 "$(T "$MC" '\w+ *>> *\w+')" "stringstream에서 >> 로 읽기"
end

CH=$(grep -oE '\w+( *>> *\w+)+' <<<"$MC" | awk '{print gsub(/>>/,"&") " " $0}' | sort -rn | head -1 | cut -d' ' -f2-)
NCH=$(grep -o '>>' <<<"$CH" | wc -l)
SV=$(sed -E 's/^(\w+) *>>.*/\1/' <<<"$CH")
V1=$(grep -oE '>> *\w+' <<<"$CH" | sed -n 1p | sed -E 's/>> *//')
V2=$(grep -oE '>> *\w+' <<<"$CH" | sed -n 2p | sed -E 's/>> *//')
V3=$(grep -oE '>> *\w+' <<<"$CH" | sed -n 3p | sed -E 's/>> *//')
[ "$NCH" -lt 3 ] && SV="@@" && V1="@@" && V2="@@" && V3="@@"
EXTR=$(grep -oE "\b$SV( *>> *\w+)+" <<<"$MC" | grep -o '>>' | wc -l)
begin "필요한 데이터 선언 및 읽기 (제목, id, 가격, 등급/할인율)" 6
sub 1 "$(T "$MC" "string +([^;()]*, *)?$V1\b")" "제목 변수(std::string) 선언"
sub 1 "$(T "$MC" "int +([^;()]*, *)?$V2\b")" "id 변수(int) 선언"
sub 1 "$(T "$MC" "int +([^;()]*, *)?$V3\b")" "가격 변수(int) 선언"
sub 1 "$([ "$NCH" -ge 3 ] && echo 1 || echo 0)" "제목, id, 가격을 >> 로 읽기"
sub 1 "$( [ "$(T "$MC" 'char +\w+')" = 1 ] || [ "$NCH" -ge 4 ] && echo 1 || echo 0)" "등급(char) 또는 4번째 값 변수 선언"
sub 1 "$([ "$EXTR" -ge 4 ] && echo 1 || echo 0)" "4번째 값(할인율/등급)도 읽기"
end

begin "데이터형 판별 (book / eBook / usedBook 구분)" 3
sub 1 "$( [ "$(T "$MC" 'else')" = 1 ] || [ "$(C "$MC" '\bif *\(')" -ge 2 ] && echo 1 || echo 0)" "if / else 분기 사용"
sub 1 "$(T "$MC" 'if *\( *!? *\(? *\w+ *>> *\w+|isdigit|\brate\b')" "숫자(할인율)인지 판별 -> eBook"
sub 1 "$(T "$MC" "'[ABC]'|isalpha|isupper|\bgrade\b")" "문자(등급)인지 판별 -> usedBook"
end

BOOKMK=$(T "$MC" "make_unique *< *([A-Za-z0-9_]+::)?book *>|unique_ptr *< *([A-Za-z0-9_]+::)?book *> *[\{\(] *new +([A-Za-z0-9_]+::)?book *[\{\(]")
EBMK=$(T "$MC" "make_unique *< *([A-Za-z0-9_]+::)?eBook *>|new +([A-Za-z0-9_]+::)?eBook *[\{\(]")
UBMK=$(T "$MC" "make_unique *< *([A-Za-z0-9_]+::)?usedBook *>|new +([A-Za-z0-9_]+::)?usedBook *[\{\(]")
PUSH=$(T "$MC" 'push_back *\(|emplace_back *\(')
begin "판별한 형으로 객체 생성 후 벡터에 추가" 3
sub 1 "$BOOKMK" "book 객체 생성 (make_unique<book> / new book)"
sub 1 "$([ "$EBMK" = 1 ] && [ "$PUSH" = 1 ] && echo 1 || echo 0)" "eBook 객체 생성 후 벡터에 추가(push_back/emplace_back)"
sub 1 "$([ "$UBMK" = 1 ] && [ "$PUSH" = 1 ] && echo 1 || echo 0)" "usedBook 객체 생성 후 벡터에 추가(push_back/emplace_back)"
end

begin "벡터 각 원소에서 print 호출 (다형성)" 2
sub 1 "$(T "$MC" '\bfor *\(')" "반복문으로 벡터 순회"
sub 1 "$(T "$MC" '(->|\.) *print *\(|<< *\*\w+')" "각 원소의 print 호출 (->print 또는 <<*p)"
end

begin "catch에서 myException을 잡아 std::cerr로 getMessage() 출력" 2
sub 1 "$(T "$MC" 'catch *\( *(const +)?([A-Za-z0-9_]+::)?myException *&? *\w* *\)')" "catch (myException& e)"
sub 1 "$(T "$MC" 'cerr *<< *\w+ *\. *getMessage *\( *\)')" "std::cerr << e.getMessage()"
end

# ======================================================================
section "5. 컴파일 (4점)"
COMPILE_OK=0; NERR=999; OUT=""; TMP=""
if [ -z "$F_MAIN" ]; then echo "  main.cpp 없음 - 컴파일 불가"
elif ! command -v g++ >/dev/null 2>&1; then echo "  [경고] g++ 없음 - 컴파일 점수 0 처리"
else
  TMP=$(mktemp -d); MD=$(dirname "$F_MAIN")
  if g++ -std=c++17 -I"$MD" -I"$DIR" -o "$TMP/a.out" "$F_MAIN" 2>"$TMP/err.txt"; then COMPILE_OK=1; NERR=0
  else NERR=$(grep -c 'error' "$TMP/err.txt"); [ "$NERR" -eq 0 ] && NERR=999; fi
fi
begin "컴파일 (성공 4점 / 오류 1~2개 수준 2점)" 4
sub 2 "$([ "$NERR" -le 2 ] && echo 1 || echo 0)" "컴파일 오류 2개 이하 (소폭 수정으로 해결 가능한 수준)"
sub 2 "$([ "$COMPILE_OK" = 1 ] && echo 1 || echo 0)" "컴파일 성공"
[ "$COMPILE_OK" = 0 ] && [ "$NERR" -ge 1 ] && [ "$NERR" -le 2 ] && [ -f "$TMP/err.txt" ] && { IT_N+="      ~ 컴파일 오류 ${NERR}개 (수동 확인 권장)"$'\n'; head -5 "$TMP/err.txt" | sed 's/^/        /'; }
[ "$COMPILE_OK" = 0 ] && [ "$NERR" -gt 2 ] && [ -f "$TMP/err.txt" ] && head -5 "$TMP/err.txt" | sed 's/^/        /'
end

if [ "$COMPILE_OK" = 1 ]; then
  echo; echo "---- 실행 결과 (참고용, 점수 없음) ----"
  ( cd "$MD" && timeout 5 "$TMP/a.out" 2>&1 | head -20 )
fi
[ -n "$TMP" ] && rm -rf "$TMP"

# ======================================================================
echo
echo "----------------------------------------"
[ "$MAXSUM" -ne 100 ] && echo "[스크립트 점검] 항목 만점 합계가 $MAXSUM 입니다 (100이어야 함)"
echo "총점: $TOTAL / 100"
exit 0
