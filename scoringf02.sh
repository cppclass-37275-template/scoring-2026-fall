#!/usr/bin/env bash
# scoringf02.sh - 기말 dayOfYear / date / dayOfWeekDate 문제 자동채점 (100점 만점)
# 사용법: bash scoringf02.sh [학생 제출 폴더(기본 .)]     전체 채점(부분점수 포함)
#         ./scoringf02.sh iN_sM    N번 항목의 M번째 하위 조건이 충족이면 exit 0, 아니면 exit 1 (Classroom 테스트용)
#         ./scoringf02.sh --list   하위 조건 목록(키|배점|항목|설명)
# 필요: bash, grep(GNU), sed, perl, awk, g++, timeout
#
# 채점 방식: 형식 항목은 주석을 제거한 코드의 정규식 검사, 동작 항목(윤년, updateDay, 파일 입력)은 컴파일 후 실행 검사.
# 동작 검사는 출제 코드의 이름(dayOfYear, date, daysInMonth, updateDay, getYear, month, day)을 그대로 썼다고 가정합니다.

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
    if (/(?<![\w:])$n\s*(\((?:[^()]++|(?1))*\))\s*(?:const)?\s*(?:override)?\s*(?::\s*(?:[\w:]+\s*(?:\{[^{}]*\}|(\((?:[^()]++|(?2))*\)))\s*,?\s*)+)?(\{(?:[^{}]++|(?3))*\})/) { print $&; }
  ' <<<"$1"
}

IT_NAME=""; IT_M=0; IT_G=0; IT_N=""; SUB_IDX=0
begin() { IT_NAME="$1"; IT_G=0; IT_N=""; SUB_IDX=0; }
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
  IT_M=$SUB_IDX   # 하위 조건 1개 = 1점
  [ "$IT_G" -gt "$IT_M" ] && IT_G=$IT_M
  TOTAL=$((TOTAL+IT_G)); MAXSUM=$((MAXSUM+IT_M)); IT_IDX=$((IT_IDX+1))
  [ "$LIST" = 1 ] || [ -n "$SEL_I" ] && return
  printf "[%2d/%2d] %s\n%s" "$IT_G" "$IT_M" "$IT_NAME" "$IT_N"
}
section() { printf "\n======== %s ========\n" "$1"; }

want() { [ "$LIST" != 1 ] && { [ -z "$SEL_I" ] || [ "$SEL_I" = $((IT_IDX+1)) ]; }; }   # 이 항목의 실행 검사가 필요한가
B()  { [ "$1" = "$2" ] && echo 1 || echo 0; }
OR() { [ "$1" = 1 ] || [ "$2" = 1 ] && echo 1 || echo 0; }        # 조건식 모양 일치 또는 실행 결과 정상

# ---------- 파일 읽기 ----------
F_EXC=$(loc myException.h); F_DOY=$(loc dayOfYear.h); F_DATE=$(loc date.h)
F_DOW=$(loc dayOfWeekDate.h); F_MAIN=$(loc main.cpp)
EXC=$(rd "$F_EXC"); DOY=$(rd "$F_DOY"); DT=$(rd "$F_DATE"); DW=$(rd "$F_DOW"); MC=$(rd "$F_MAIN")

TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
INC=(-I"$DIR"); [ -n "$F_DATE" ] && INC+=(-I"$(dirname "$F_DATE")"); [ -n "$F_MAIN" ] && INC+=(-I"$(dirname "$F_MAIN")")

echo "scoringf02 채점 시작 (폴더: $DIR)"
for f in myException.h dayOfYear.h date.h dayOfWeekDate.h main.cpp; do
  p=$(loc "$f"); [ -z "$p" ] && echo "  ! $f 파일 없음"
done

# ======================================================================
section "1. 네임스페이스"
NSPAT='namespace +[A-Za-z]+[0-9]{7} *\{'
begin "헤더 파일의 namespace를 본인이름학번으로 변경"
sub 1 "$(T "$EXC" "$NSPAT")" "myException.h"
sub 1 "$(T "$DOY" "$NSPAT")" "dayOfYear.h"
sub 1 "$(T "$DT"  "$NSPAT")" "date.h"
sub 1 "$(T "$DW"  "$NSPAT")" "dayOfWeekDate.h"
end

NSLIST=$(printf '%s\n' "$EXC" "$DOY" "$DT" "$DW" | grep -oE 'namespace +[A-Za-z]+[0-9]{7}' | sed -E 's/namespace +//' | sort -u)
[ "$(wc -w <<<"$NSLIST")" -gt 1 ] && echo "  [참고] 파일마다 네임스페이스 이름이 다릅니다: $(echo $NSLIST)"
ok=0
for ns in $NSLIST; do
  if [ "$(T "$MC" "using +namespace +$ns *;")" = 1 ] || [ "$(T "$MC" "$ns *::")" = 1 ]; then ok=1; fi
done
begin "main.cpp의 네임스페이스 사용"
sub 1 "$ok" "using namespace 본인이름학번; 또는 본인이름학번::클래스"
end

# 실행 검사용 프로그램: dayOfYear& 를 통해 호출하므로 virtual 오버라이딩까지 확인됨
NS=$(grep -oE 'namespace +[A-Za-z_][A-Za-z0-9_]*' <<<"$DT" | head -1 | awk '{print $2}')
PROBE_DONE=0; PROBE=""
probe() {
  [ "$PROBE_DONE" = 1 ] && return; PROBE_DONE=1
  [ -z "$F_DATE" ] && return
  cat >"$TMP/probe.cpp" <<CPP
#include <iostream>
#include <string>
#include "date.h"
${NS:+using namespace $NS;}
struct A : dayOfYear {
  static int dim(int y, int m) { date d; d.setYear(y); d.*&A::month = m; dayOfYear& b = d; return (b.*&A::daysInMonth)(); }
  static void upd(const char* tag, int y, int m, int day) {
    date d; d.setYear(y); d.*&A::month = m; d.*&A::day = day; dayOfYear& b = d; (b.*&A::updateDay)();
    std::cout << tag << '=' << d.getYear() << '-' << d.getMonth() << '-' << d.getDay() << std::endl;
  }
};
int main() {
  try {
    std::cout << "L=" << A::dim(2024,2) << std::endl;
    std::cout << "C=" << A::dim(2000,2) << ',' << A::dim(1900,2) << std::endl;
    std::cout << "N=" << A::dim(2026,2) << std::endl;
    std::cout << "A=" << A::dim(2026,4) << std::endl;
    std::cout << "D=" << A::dim(2024,12) << std::endl;
    A::upd("K", 2026, 5, 10);
    A::upd("Y", 2026, 12, 40);
    A::upd("F", 2024, 2, 30);
    A::upd("M", 2026, 1, 70);
  } catch (...) { return 1; }
}
CPP
  if g++ -std=c++17 "${INC[@]}" -o "$TMP/probe" "$TMP/probe.cpp" 2>"$TMP/probe.err"; then PROBE=$(timeout 3 "$TMP/probe" 2>/dev/null)
  else echo "  [참고] date.h 실행 검사 컴파일 실패:"; grep -m3 'error' "$TMP/probe.err" | sed 's/^/        /'; fi
}
P() { grep -qx -- "$1" <<<"$PROBE" && [ "$2" = 1 ] && echo 1 || echo 0; }   # 출력 줄 일치 && 오버라이딩 존재

DIMB=$(fbody "$DT" daysInMonth); HD=$([ -n "$DIMB" ] && echo 1 || echo 0)
UPB=$(fbody "$DT" updateDay);    HU=$([ -n "$UPB" ] && echo 1 || echo 0)

# ======================================================================
section "2. dayOfYear.h 수정"
want && probe
begin "daysInMonth, updateDay를 가상함수로 변경"
sub 1 "$(T "$DOY" 'virtual +int +daysInMonth *\( *\) *const')" "virtual int daysInMonth() const"
sub 1 "$(T "$DOY" 'virtual +void +updateDay *\( *\)')" "virtual void updateDay()"
sub 1 "$(P 'L=29' $HD)" "[실행] dayOfYear&로 호출해도 date::daysInMonth 동작"
sub 1 "$(P 'Y=2027-1-9' $HU)" "[실행] dayOfYear&로 호출해도 date::updateDay 동작"
end

# ======================================================================
section "3. date.h"
ACC=$(perl -0777 -ne 'if (/class\s+date\b[^{]*\{(.*?)\bint\s+year\b/s) { my @a = ($1 =~ /\b(public|protected|private)\s*:/g); print @a ? $a[-1] : "private"; }' <<<"$DT")
begin "year를 protected로 변경"
sub 1 "$(B "$ACC" protected)" "int year;를 protected 영역에 선언"
end

want && probe
DIM_ALL=0; [ "$(P 'L=29' $HD)$(P 'C=29,28' $HD)$(P 'N=28' $HD)$(P 'A=30' $HD)$(P 'D=31' $HD)" = 11111 ] && DIM_ALL=1
begin "daysInMonth() 오버라이딩"
sub 1 "$(T "$DT" '\bdaysInMonth *\( *\)')" "date에 daysInMonth() 정의"
sub 1 "$(T "$DT" 'int +daysInMonth *\( *\) *const')" "int daysInMonth() const 시그니처"
sub 1 "$(OR "$(T "$DIMB" '[Ll]eap|% *400')" $DIM_ALL)" "윤년 조건식 사용"
sub 1 "$(OR "$(T "$DIMB" '(month|getMonth *\( *\)) *[!=]= *2\b|\b2 *[!=]= *(month|getMonth)|case +2\b')" $DIM_ALL)" "2월인지 확인"
sub 1 "$(OR "$(T "$DIMB" '\b29\b|\+ *1\b')" $DIM_ALL)" "29일 리턴"
sub 1 "$(T "$DIMB" 'dayOfYear *:: *daysInMonth *\( *\)')" "그 외에는 dayOfYear::daysInMonth() 리턴"
sub 1 "$([ "$(P 'L=29' $HD)" = 1 ] && [ "$(P 'C=29,28' $HD)" = 1 ] && echo 1 || echo 0)" "[실행] 윤년 2월 -> 29일"
sub 1 "$(P 'N=28' $HD)" "[실행] 평년 2월 -> 28일"
sub 1 "$(P 'A=30' $HD)" "[실행] 4월 -> 30일"
sub 1 "$(P 'D=31' $HD)" "[실행] 12월 -> 31일"
end

want && probe
UPD_ALL=0; [ "$(P 'K=2026-5-10' $HU)$(P 'Y=2027-1-9' $HU)$(P 'F=2024-3-1' $HU)$(P 'M=2026-3-11' $HU)" = 1111 ] && UPD_ALL=1
begin "updateDay() 오버라이딩"
sub 1 "$(T "$DT" '\bupdateDay *\( *\)')" "date에 updateDay() 정의"
sub 1 "$(T "$DT" 'void +updateDay *\( *\)')" "void updateDay() 시그니처"
sub 1 "$(OR "$(T "$UPB" '\bwhile *\(|\bfor *\(')" $UPD_ALL)" "반복문 사용"
sub 1 "$(OR "$([ "$(C "$UPB" 'daysInMonth *\( *\)')" -ge 2 ] && echo 1 || echo 0)" $UPD_ALL)" "반복문 안에서 maxDay 갱신"
sub 1 "$(OR "$(T "$UPB" 'day *-=|day *= *day *-')" $UPD_ALL)" "day에서 그 달의 날수 빼기"
sub 1 "$(OR "$(T "$UPB" 'month *\+=|month *\+\+|\+\+ *month|month *= *[^;]*month')" $UPD_ALL)" "month 증가"
sub 1 "$(OR "$(T "$UPB" 'month *(> *12|>= *13|== *13|<= *12|< *13)|(12 *<|13 *<=|13 *==) *month|month[^;]*% *12|month[^;]*/ *12')" $UPD_ALL)" "month가 12보다 큰지 확인"
sub 1 "$(OR "$(T "$UPB" 'year *\+=|year *\+\+|\+\+ *year|year *= *[^;]*year|setYear *\(')" $UPD_ALL)" "year + 1"
sub 1 "$(P 'K=2026-5-10' $HU)" "[실행] 정상 날짜는 그대로 유지"
sub 1 "$(P 'Y=2027-1-9' $HU)" "[실행] 2026년 12월 40일 -> 2027년 1월 9일"
sub 1 "$(P 'F=2024-3-1' $HU)" "[실행] 2024년 2월 30일 -> 3월 1일"
sub 1 "$(P 'M=2026-3-11' $HU)" "[실행] 2026년 1월 70일 -> 3월 11일"
end

# ======================================================================
section "4. dayOfWeekDate.h"
begin "전처리기"
sub 1 "$(T "$DW" '#pragma +once|#ifndef +\w+ *#define')" "#pragma once (또는 include guard)"
sub 1 "$(T "$DW" '#include *"date\.h"')" '#include "date.h"'
sub 1 "$(T "$DW" '#include *<string>')" "#include <string>"
end

begin "네임스페이스 안에서 date를 public 상속"
sub 1 "$(T "$DW" 'class +dayOfWeekDate')" "class dayOfWeekDate 정의"
sub 1 "$(T "$DW" 'class +dayOfWeekDate *(final *)?: *public +([A-Za-z0-9_]+::)?date *\{')" "public 상속"
sub 1 "$(T "$DW" 'namespace +[A-Za-z0-9_]+ *\{.*class +dayOfWeekDate')" "namespace 안에 class 정의"
end

DW_NOPUB=$(perl -0777 -pe 's/public\s*:.*?(?=(?:private|protected)\s*:|\z)//gs' <<<"$DW")
begin "private std::string dayOfWeek"
sub 1 "$(T "$DW" 'string +dayOfWeek *(;|\{|=)')" "std::string dayOfWeek 선언"
sub 1 "$(T "$DW_NOPUB" 'string +dayOfWeek *(;|\{|=)')" "private 영역에 선언"
end

CT=$(fbody "$DW" dayOfWeekDate)
PL=$(perl -0777 -ne 'print $1 if /^\w+\s*\(((?:[^()]++|\((?:[^()]*)\))*)\)/' <<<"$CT")
NP=0; [ -n "$(tr -d ' ' <<<"$PL")" ] && NP=$(( $(tr -cd ',' <<<"$PL" | wc -c) + 1 ))
ND=$(tr -cd '=' <<<"$PL" | wc -c)
begin "생성자"
sub 1 "$([ -n "$CT" ] && echo 1 || echo 0)" "생성자 인라인 정의"
sub 1 "$([ "$NP" -ge 4 ] && echo 1 || echo 0)" "매개변수 4개(년, 월, 일, 요일)"
sub 1 "$(T "$PL" 'string')" "요일 매개변수가 std::string"
sub 1 "$(T "$CT" '[:,] *([A-Za-z0-9_]+::)?date *[\{\(] *\w+ *, *\w+ *, *\w+ *[\}\)]')" "부모 생성자 date{y,m,d} 호출"
sub 1 "$(T "$CT" 'dayOfWeek *[\{\(] *[^{}()]+[\}\)]|dayOfWeek *= *[A-Za-z_"]')" "dayOfWeek 초기화"
sub 1 "$([ "$NP" -ge 4 ] && [ "$ND" -ge "$NP" ] && echo 1 || echo 0)" "모든 매개변수에 기본값 설정"
end

begin "get 함수"
sub 1 "$(T "$DW" 'string *&? *get\w* *\( *\)')" "std::string을 리턴하는 get 함수"
sub 1 "$(T "$DW" 'get\w* *\( *\) *const')" "const 멤버함수"
sub 1 "$(T "$DW" 'get\w* *\( *\)[^{};]*\{ *return +(this *-> *)?dayOfWeek *;')" "return dayOfWeek"
end

begin "set 함수"
sub 1 "$(T "$DW" 'void +set\w* *\(')" "void set 함수"
sub 1 "$(T "$DW" 'set\w* *\( *(const +)?(std::)?string *&? *\w+ *\)')" "std::string 매개변수"
sub 1 "$(T "$DW" 'set\w* *\([^)]*string[^)]*\) *\{[^{}]*dayOfWeek *=')" "dayOfWeek에 대입"
end

PB=$(fbody "$DW" print)
begin "print 오버라이딩"
sub 1 "$(T "$DW" 'void +print *\(')" "void print 함수"
sub 1 "$(T "$DW" 'print *\( *(std::)?ostream *&')" "std::ostream& 매개변수"
sub 1 "$(T "$DW" 'print *\([^)]*= *(std::)?cout *\)')" "기본값 std::cout"
sub 1 "$(T "$DW" 'print *\([^)]*\) *const')" "const 멤버함수"
sub 1 "$(T "$PB" 'date *:: *print *\(|getYear *\(')" "date::print 호출 (또는 년월일 직접 출력)"
sub 1 "$(T "$PB" '<< *(this *-> *)?dayOfWeek\b|<< *get\w*(Day|Week)\w* *\(')" "dayOfWeek 출력"
sub 1 "$(T "$PB" '\{.*\bos\w* *<<|\{.*\bout\w* *<<')" "매개변수 스트림으로 출력"
end

DWOK=0
if want && [ -n "$F_DOW" ]; then
  printf '#include <iostream>\n#include <string>\n#include "dayOfWeekDate.h"\n%s\nint main(){ dayOfWeekDate d; d.print(); }\n' "${NS:+using namespace $NS;}" >"$TMP/dw.cpp"
  g++ -std=c++17 -fsyntax-only "${INC[@]}" -I"$(dirname "$F_DOW")" "$TMP/dw.cpp" 2>/dev/null && DWOK=1
fi
begin "dayOfWeekDate 객체 컴파일"
sub 1 "$DWOK" "[컴파일] 기본 생성자로 객체 생성 후 print 호출"
end

BUILD_DONE=0; COMPILE_OK=0; NERR=999
build() {
  [ "$BUILD_DONE" = 1 ] && return; BUILD_DONE=1
  [ -z "$F_MAIN" ] && { echo "  main.cpp 없음 - 컴파일 불가"; return; }
  if g++ -std=c++17 "${INC[@]}" -o "$TMP/a.out" "$F_MAIN" 2>"$TMP/err.txt"; then COMPILE_OK=1; NERR=0
  else NERR=$(grep -c 'error' "$TMP/err.txt"); [ "$NERR" -eq 0 ] && NERR=999; head -5 "$TMP/err.txt" | sed 's/^/        /'; fi
}
OUT=""; ERR=""; RC=1; L1=0; RUN_DONE=0; RUN_ALL=0; NOFILE_OK=0
runmain() {
  [ "$RUN_DONE" = 1 ] && return; RUN_DONE=1
  build
  [ "$COMPILE_OK" = 1 ] || return
  mkdir -p "$TMP/run" "$TMP/nofile"
  printf '3 5\n7 9 2031\n11 23 2042 Fri\n' >"$TMP/run/dateInfo.txt"
  OUT=$(cd "$TMP/run" && timeout 3 "$TMP/a.out" 2>/dev/null </dev/null); RC=$?
  ERR=$(cd "$TMP/nofile" && timeout 3 "$TMP/a.out" 2>&1 >/dev/null </dev/null | head -20)
  grep -E 'Mar\. 05' <<<"$OUT" | grep -qvE '[0-9]{4}, *Mar' && L1=1
  [ "$L1" = 1 ] && [ "$(T "$OUT" '2031, *Jul\. 09')" = 1 ] && [ "$(T "$OUT" '2042, *Nov\. 23')" = 1 ] && RUN_ALL=1
  NOFILE_OK=$(T "$ERR" 'File open failed')
}

# ======================================================================
section "5. main.cpp 코드"
begin "필요한 헤더 포함"
for h in fstream sstream string vector memory; do sub 1 "$(T "$MC" "#include *<$h>")" "<$h>"; done
sub 1 "$(T "$MC" '#include *"dayOfWeekDate\.h"')" '"dayOfWeekDate.h"'
end

begin "try / catch 구문"
sub 1 "$(T "$MC" '\btry *\{')" "try 구문"
sub 1 "$(T "$MC" '\bcatch *\(')" "catch 구문"
end

begin "벡터 선언"
sub 1 "$(T "$MC" 'unique_ptr *<')" "std::unique_ptr 사용"
sub 1 "$(T "$MC" 'vector *< *(std::)?unique_ptr *< *([A-Za-z0-9_]+::)?dayOfYear *> *> *\w+')" "vector<unique_ptr<dayOfYear>> 변수"
end

FS=$(grep -oE 'ifstream +\w+' <<<"$MC" | head -1 | awk '{print $2}'); [ -z "$FS" ] && FS="@@"
want && runmain
begin "파일 연결과 예외"
sub 1 "$(T "$MC" 'ifstream +\w+')" "ifstream 선언"
sub 1 "$(T "$MC" '"dateInfo\.txt"')" '"dateInfo.txt" 연결'
sub 1 "$(OR "$(T "$MC" "is_open *\( *\)|\.(fail|good|bad) *\( *\)|if *\( *(! *\(? *)?$FS *(\)|[!=]=)|\b$FS *\?")" $NOFILE_OK)" "연결 성공 여부 확인"
sub 1 "$(OR "$(T "$MC" 'throw +([A-Za-z0-9_]+::)?myException *[\{\(]')" $NOFILE_OK)" "throw myException"
sub 1 "$(T "$MC" '"File open failed')" '메시지 "File open failed"'
end

LV=$(grep -oE 'getline *\( *\w+ *, *\w+' <<<"$MC" | head -1 | sed -E 's/.*, *//'); [ -z "$LV" ] && LV="@@"
want && runmain
begin "한 줄씩 읽기"
sub 1 "$(T "$MC" '\bgetline *\(')" "std::getline 사용"
sub 1 "$(OR "$(T "$MC" "while *\([^{;]*getline|for *\([^{]*getline|while *\( *(! *)?$FS\b|\.eof *\( *\)|\.peek *\( *\)")" $RUN_ALL)" "파일 끝까지 반복"
sub 1 "$(T "$MC" "string +([^;()]*, *)?$LV\b")" "읽은 줄을 저장할 std::string"
end

begin "stringstream 처리"
sub 1 "$(T "$MC" 'i?stringstream +\w+')" "stringstream 선언"
sub 1 "$(T "$MC" "stringstream +\w+ *[\{\(] *$LV *[\}\)]|\w+ *<< *$LV\b|\.str *\( *$LV *\)")" "읽은 줄을 stringstream에 넣기"
sub 1 "$(T "$MC" '>> *\w+')" ">> 로 값 읽기"
end

want && runmain
begin "데이터형 판별"
sub 1 "$(OR "$([ "$(C "$MC" '\bif *\(')" -ge 2 ] || [ "$(T "$MC" '\bswitch *\(')" = 1 ] && echo 1 || echo 0)" $RUN_ALL)" "if 분기 2개 이상"
sub 1 "$(OR "$(T "$MC" 'if *\([^{;]*>> *\w+|while *\([^{;]*>>|\. *(eof|fail|good|peek|size) *\(|switch *\( *\w*([Cc]ount|cnt|num|n)\b|([Cc]ount|cnt) *[=<>!]=|istream_iterator|std::count *\(')" $RUN_ALL)" "읽기 성공 여부(값의 개수)로 판별"
end

mk() { T "$MC" "make_unique *< *([A-Za-z0-9_]+::)?$1 *>|new +([A-Za-z0-9_]+::)?$1\b"; }
begin "객체 생성 후 벡터에 추가"
sub 1 "$(mk dayOfYear)" "dayOfYear 객체"
sub 1 "$(mk date)" "date 객체"
sub 1 "$(mk dayOfWeekDate)" "dayOfWeekDate 객체"
sub 1 "$(T "$MC" 'push_back *\(|emplace_back *\(')" "벡터에 추가"
end

begin "벡터 원소 출력"
sub 1 "$(T "$MC" '\bfor *\(|for_each')" "반복문으로 벡터 순회"
sub 1 "$(T "$MC" '(->|\.) *print *\(|<< *\*\w+')" "각 원소의 print 호출"
end

begin "catch 처리"
sub 1 "$(T "$MC" 'catch *\( *(const +)?([A-Za-z0-9_]+::)?myException *&? *\w* *\)')" "catch (myException& e)"
sub 1 "$(T "$MC" 'cerr *<<')" "std::cerr 사용"
sub 1 "$(T "$MC" 'getMessage *\( *\)')" "getMessage() 출력"
end

# ======================================================================
section "6. 컴파일"
want && build
begin "컴파일"
sub 1 "$([ "$NERR" -le 2 ] && echo 1 || echo 0)" "컴파일 오류 2개 이하"
sub 1 "$COMPILE_OK" "컴파일 성공"
end

# ======================================================================
section "7. 실행 결과 (채점용 dateInfo.txt 사용)"
want && runmain
begin "실행 결과"
sub 1 "$([ "$RC" = 0 ] && [ -n "$OUT" ] && echo 1 || echo 0)" "출력 후 정상 종료"
sub 1 "$L1" "dayOfYear: Mar. 05"
sub 1 "$(T "$OUT" '2031, *Jul\. 09')" "date: 2031, Jul. 09"
sub 1 "$(T "$OUT" '2042, *Nov\. 23')" "dayOfWeekDate: 2042, Nov. 23"
sub 1 "$(T "$OUT" '\bFri\b')" "dayOfWeekDate: 요일 Fri"
sub 1 "$(T "$ERR" 'File open failed')" "파일이 없으면 std::cerr에 File open failed"
end

# ======================================================================
echo
echo "----------------------------------------"
[ "$MAXSUM" -ne 100 ] && echo "[스크립트 점검] 항목 만점 합계가 $MAXSUM 입니다 (100이어야 함)"
echo "총점: $TOTAL / 100"
exit 0
