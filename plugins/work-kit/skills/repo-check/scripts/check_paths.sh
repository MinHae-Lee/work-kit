#!/usr/bin/env bash
# CLAUDE.md에 적힌 경로가 레포에 실제로 있는지 검사한다.
# 사용법: bash check_paths.sh [레포_루트=.] [직접 관리하는 서브모듈 경로 …]
# 출력: 문제마다 "코드<TAB>문서:줄<TAB>경로<TAB>후보" 한 줄, 마지막에 "TOTAL<TAB>검사한 경로 수".
#       MISSING이 있으면 exit 1, 없으면 exit 0. 루트나 서브모듈 폴더가 없으면 stderr에 안내하고 exit 2.
#   MISSING   레포에 없음. 후보는 같은 이름의 파일이 있는 다른 위치(최대 3개)
#   IGNORED   git이 무시하는 경로. 빌드 결과물이나 개인 설정일 수 있다
# 검사하는 문서: git이 무시하는 폴더와 인자로 받지 않은 서브모듈을 뺀 모든 CLAUDE.md. CLAUDE.md 파일만 무시한 경우는 검사한다.
# 검사하는 것: `인라인 코드`로 적은 경로와 마크다운 링크. 코드 블록 안은 보지 않는다.
#   - 폴더가 붙은 경로: 루트 → 문서 폴더 → (서브모듈 문서면) 서브모듈 루트 기준으로 찾는다.
#   - 폴더 없는 이름: 레포에 있는 확장자일 때만 파일로 보고, 같은 이름이 어디든 있으면 통과한다.
#   - 링크: 문서 폴더 기준으로만 찾는다.
# 결과는 후보다. `A/B/C`처럼 경로가 아닌 글자도 나올 수 있으므로 읽고 판단한다.
# bash 3.2와 perl(macOS 기본)에서 돈다.
set -u
root=${1:-.}
[ -d "$root" ] || { echo "폴더가 없다: $root" >&2; exit 2; }
[ $# -gt 0 ] && shift
exec perl - "$root" "$@" <<'PERL'
use strict; use warnings; use utf8;
use Encode qw(decode encode); use Unicode::Normalize qw(NFC);
use File::Find ();
binmode STDOUT, ':encoding(UTF-8)';

my $root = shift @ARGV;
chdir $root or die "열 수 없다: $root\n";
my @own = map { my $p = NFC(decode('UTF-8', $_)); $p =~ s{^\./}{}; $p =~ s{/+$}{}; $p } grep { $_ ne '' } @ARGV;
for (@own) { next if !m{^/} && -d raw($_); print STDERR raw("서브모듈 폴더가 없다(레포 루트 기준으로 적는다): $_\n"); exit 2 }

sub raw { encode('UTF-8', $_[0]) }
sub git_z {                       # git 출력(-z)을 NFC 이름 목록으로
  my ($dir, @args) = @_;
  open my $fh, '-|', 'git', '-C', raw($dir), @args or return ();
  local $/; my $out = <$fh>; close $fh;
  return map { NFC(decode('UTF-8', $_)) } split /\0/, defined $out ? $out : '';
}

# 레포의 파일 목록. 서브모듈 안까지 모으고, 초기화하지 않은 서브모듈은 따로 적어 둔다.
my (%exists, %by_name, %ext, @uninit, %files_of);
my $is_git = system("git rev-parse --is-inside-work-tree >/dev/null 2>&1") == 0;
sub collect {
  my ($dir) = @_;                 # ''은 루트, 아니면 'libs/x'
  my $at = $dir eq '' ? '.' : $dir;
  my %gone = map { $_ => 1 } git_z($at, 'ls-files', '-z', '-d');
  my %link = map { /^160000 \S+ \d+\t(.*)$/s ? ($1 => 1) : () } git_z($at, 'ls-files', '-z', '-s');
  for my $f (git_z($at, 'ls-files', '-z', '-c', '-o', '--exclude-standard')) {
    $f =~ s{/$}{};
    my $p = $dir eq '' ? $f : "$dir/$f";
    if ($link{$f}) {
      add($p);
      if (-e raw("$p/.git")) { collect($p) } else { push @uninit, $p }
      next;
    }
    next if $gone{$f};
    add($p); push @{ $files_of{$dir} }, $p;
    my ($name) = $p =~ m{([^/]+)$};
    push @{ $by_name{$name} }, $p unless grep { $_ eq $p } @{ $by_name{$name} || [] };
    $ext{$1} = 1 if $name =~ /[^.]\.([^.]+)$/;
  }
  # CLAUDE.md 파일만 무시한 레포도 검사한다. 무시한 폴더는 'build/'처럼 폴더로만 나와 걸러진다
  for my $f (grep { m{(?:^|/)CLAUDE\.md$} } git_z($at, 'ls-files', '-z', '-o', '-i', '--exclude-standard', '--directory')) {
    my $p = $dir eq '' ? $f : "$dir/$f";
    add($p); push @{ $files_of{$dir} }, $p;
  }
}
sub add { my $p = shift; while ($p ne '' && !$exists{$p}) { $exists{$p} = 1; $p =~ s{/?[^/]+$}{} } }
if ($is_git) { collect('') }
else {
  File::Find::find({ no_chdir => 1, wanted => sub {
    return unless -f $_;
    my $p = NFC(decode('UTF-8', $_)); $p =~ s{^\./}{};
    add($p); push @{ $files_of{''} }, $p;
    my ($name) = $p =~ m{([^/]+)$}; push @{ $by_name{$name} }, $p;
    $ext{$1} = 1 if $name =~ /[^.]\.([^.]+)$/;
  } }, '.');
}
my @all = keys %exists;

sub norm {                        # './', '../'를 정리한다. 루트 밖이면 undef
  my @out;
  for my $c (split m{/+}, $_[0]) {
    next if $c eq '' || $c eq '.';
    if ($c eq '..') { return undef unless @out; pop @out } else { push @out, $c }
  }
  return join '/', @out;
}
sub via_symlink {                 # 링크된 폴더 안은 git 목록에 없으므로 파일을 직접 본다
  my $p = shift;
  while ($p =~ s{/[^/]+$}{}) { return 1 if -l raw($p) }
  return 0;
}
sub present {
  my $p = shift;
  return 1 if $p eq '';
  return $exists{$p} || (via_symlink($p) && -e raw($p)) unless $p =~ /\*/;
  my $re = join '', map { $_ eq '**/' ? '(?:.*/)?' : $_ eq '**' ? '.*' : $_ eq '*' ? '[^/]*' : quotemeta } $p =~ m{\*\*/|\*\*|\*|[^*]+}g;
  return scalar grep { /^$re$/ } @all;
}
sub ignored {
  my $p = shift;
  return 0 if !$is_git || $p =~ /\*/ || via_symlink($p);
  for my $q ($p, "$p/") {         # 없는 폴더는 끝에 /가 있어야 'build/' 규칙에 걸린다
    return 1 if system('git', 'check-ignore', '-q', '--no-index', '--', raw($q)) == 0;
  }
  return 0;
}

my ($total, @rows) = (0);
sub check {
  my ($doc, $line, $text, $is_link, $seen) = @_;
  $text = NFC($text);
  my ($dir) = $doc =~ m{^(.*)/[^/]+$}; $dir = '' unless defined $dir;
  my ($sub) = grep { index($doc, "$_/") == 0 } @own;
  if ($is_link) {
    $text =~ s/^<(.*)>$/$1/; $text =~ s/[#?].*$//;
    return if $text eq '' || $text =~ m{^[A-Za-z][A-Za-z0-9+.-]*:|^/};
    my $bytes = encode('UTF-8', $text); $bytes =~ s/%([0-9A-Fa-f]{2})/chr hex $1/ge;
    $text = NFC(decode('UTF-8', $bytes));
  } else {
    $text =~ s/:\d+(?:-\d+)?$//;
    return if $text =~ /[\s<>(){}\[\]\$=;,"'|&!?\\:]/ || $text =~ m{^[-~/@#]} || $text !~ /[^.*\/]/;
    if ($text !~ m{/}) { return unless $text =~ /[^.]\.([^.*]+)$/ && $ext{$1} }
  }
  (my $key = $text) =~ s{/+$}{};
  return if $seen->{$is_link ? "링크 $key" : $key}++;   # 링크는 기준이 달라 따로 센다

  my @bases = $is_link ? ($dir) : ('', $dir, defined $sub ? ($sub) : ());
  my @tries = grep { defined } map { norm($_ eq '' ? $text : "$_/$text") } @bases;
  return if grep { my $t = $_; grep { index($t, "$_/") == 0 } @uninit } @tries;   # 확인할 수 없음
  $total++;
  my ($name) = $key =~ m{([^/]+)$};
  if (!$is_link && $text !~ m{/}) {
    return if $by_name{$name};
    if ($name =~ /\*/) { return if present("**/$name") }
  }
  return if grep { present($_) } @tries;
  my $code = (grep { ignored($_) } @tries) ? 'IGNORED' : 'MISSING';
  my @cand = $code eq 'MISSING' ? sort @{ $by_name{$name} || [] } : ();
  splice @cand, 3 if @cand > 3;
  push @rows, [$doc, $line, $text, $code, join(', ', @cand)];
}

for my $doc (sort grep { m{(?:^|/)CLAUDE\.md$} } map { @{ $files_of{$_} || [] } } '', @own) {
  open my $fh, '<:encoding(UTF-8)', raw($doc) or next;
  my ($fence, %seen) = ('');
  while (my $l = <$fh>) {
    if ($fence ne '') {           # 닫는 줄: 같은 글자가 여는 줄만큼 이상
      $fence = '' if $l =~ /^[\s>]*(`{3,}|~{3,})\s*$/ && index($1, $fence) == 0;
      next;
    }
    # 여는 줄: 목록·인용 안에서도 시작한다. ```한 줄``` 은 코드 블록이 아니다
    if ($l =~ /^(?:\s|>|[-*+]\s|\d+[.)]\s)*(`{3,}(?=[^`]*$)|~{3,})/) { $fence = $1; next }
    while ($l =~ /`([^`]+)`/g) { check($doc, $., $1, 0, \%seen) }
    $l =~ s/`[^`]*`/x/g;
    while ($l =~ /\]\((<[^>]+>|[^)\s]+)/g) { check($doc, $., $1, 1, \%seen) }
  }
}
for (sort { $a->[0] cmp $b->[0] || $a->[1] <=> $b->[1] || $a->[2] cmp $b->[2] } @rows) {
  print "$_->[3]\t$_->[0]:$_->[1]\t$_->[2]\t$_->[4]\n";
}
print "TOTAL\t$total\n";
exit((grep { $_->[3] eq 'MISSING' } @rows) ? 1 : 0);
PERL
