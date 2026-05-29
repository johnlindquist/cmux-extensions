#!/usr/bin/env perl
#
# cmux-jsonc-merge.pl
#
# Comment-preserving, marker-block merger for ~/.config/cmux/cmux.json.
#
# cmux.json is user-owned JSONC: it has // and /* */ comments, trailing commas,
# and often a large commented-out template. cmux preprocesses JSONC before
# decoding, so we MUST NOT round-trip the file through a JSON writer (that would
# destroy the user's comments and formatting). Instead we own a small marker
# block inside `actions` (and optionally `shortcuts.bindings`) and only ever
# insert/replace/remove that block. Everything else in the file is preserved
# byte-for-byte.
#
# Install:   insert (or replace) the extension's managed block.
# Uninstall: remove the extension's managed block.
#
# Safety: refuses to install when a target id already exists OUTSIDE the
# extension's own managed block (so we never clobber a user-authored action).
#
# Dependencies: only core Perl (Getopt::Long, File::Basename) — always present
# on macOS. No JSON parser needed here; we do a comment-aware structural scan.
use strict;
use warnings;
use Getopt::Long qw(GetOptions);
use File::Basename qw(dirname);

my $mode             = "install";
my $config_path      = "";
my $extension_id     = "";
my $actions_fragment = "";
my $actions_ids      = "";
my $shortcuts_fragment = "";
my $shortcut_ids     = "";

GetOptions(
    "mode=s"              => \$mode,
    "config=s"            => \$config_path,
    "extension-id=s"      => \$extension_id,
    "actions-fragment=s"  => \$actions_fragment,
    "actions-ids=s"       => \$actions_ids,
    "shortcuts-fragment=s" => \$shortcuts_fragment,
    "shortcut-ids=s"      => \$shortcut_ids,
) or die "invalid arguments\n";

die "--config is required\n"        unless $config_path;
die "--extension-id is required\n"  unless $extension_id;
die "--mode must be install or uninstall\n"
    unless $mode eq "install" || $mode eq "uninstall";

if ($mode eq "uninstall" && !-e $config_path) {
    exit 0;
}

my @action_ids   = split_ids($actions_ids);
my @shortcut_ids = split_ids($shortcut_ids);

my $text;
if (-e $config_path) {
    $text = read_file($config_path);
    if ($text !~ /\S/) {
        $text = default_config_text();
    }
} else {
    $text = default_config_text();
}

# Always strip any previously-installed block for this extension first; that
# makes install idempotent (it becomes "replace") and uninstall trivial.
$text = remove_managed_blocks($text, $extension_id);

if ($mode eq "install") {
    if ($actions_fragment ne "") {
        my $body = extract_object_body(read_file($actions_fragment), "actions fragment");
        if ($body =~ /\S/) {
            ensure_no_action_conflicts($text, \@action_ids);
            $text = insert_actions_block($text, $extension_id, $body);
        }
    }
    if ($shortcuts_fragment ne "") {
        my $body = extract_object_body(read_file($shortcuts_fragment), "shortcuts fragment");
        if ($body =~ /\S/) {
            ensure_no_shortcut_conflicts($text, \@shortcut_ids);
            $text = insert_shortcuts_block($text, $extension_id, $body);
        }
    }
}

write_file_atomic($config_path, $text);
exit 0;

sub default_config_text {
    return "{\n"
        . "  \"\$schema\": \"https://raw.githubusercontent.com/manaflow-ai/cmux/main/web/data/cmux.schema.json\",\n"
        . "  \"schemaVersion\": 1\n"
        . "}\n";
}

sub split_ids {
    my ($raw) = @_;
    $raw //= "";
    my @ids;
    for my $part (split /,/, $raw) {
        $part =~ s/^\s+//;
        $part =~ s/\s+$//;
        push @ids, $part if length $part;
    }
    return @ids;
}

sub read_file {
    my ($path) = @_;
    open my $fh, "<", $path or die "failed to read $path: $!\n";
    binmode $fh;
    my $data = do { local $/; <$fh> };
    close $fh;
    return $data;
}

sub write_file_atomic {
    my ($path, $data) = @_;
    my $dir = dirname($path);
    mkdir_p($dir);
    my $tmp  = "$path.tmp.$$";
    my $perm = -e $path ? ((stat($path))[2] & 07777) : 0600;
    open my $fh, ">", $tmp or die "failed to write $tmp: $!\n";
    binmode $fh;
    print {$fh} $data;
    close $fh or die "failed to close $tmp: $!\n";
    chmod $perm, $tmp;
    rename $tmp, $path or die "failed to replace $path: $!\n";
}

sub mkdir_p {
    my ($dir) = @_;
    return if -d $dir;
    my @parts = split m{/+}, $dir;
    my $path = "";
    if ($dir =~ m{^/}) { $path = "/"; }
    for my $part (@parts) {
        next if $part eq "";
        $path = $path eq "/" ? "/$part" : ($path eq "" ? $part : "$path/$part");
        mkdir $path if !-d $path;
    }
}

sub remove_managed_blocks {
    my ($s, $ext) = @_;
    my $qext = quotemeta($ext);
    for my $section ("actions", "shortcuts", "shortcuts-bindings") {
        my $qsection = quotemeta($section);
        $s =~ s{
            \n?
            [ \t]*//[ \t]*cmux-extension:$qext[ \t]+$qsection[ \t]+begin[^\n]*\n
            .*?
            [ \t]*//[ \t]*cmux-extension:$qext[ \t]+$qsection[ \t]+end[^\n]*
            (?:\n)?
        }{\n}gsx;
    }
    # Collapse runs of blank lines we may have introduced.
    $s =~ s/\n{4,}/\n\n\n/g;
    return $s;
}

sub extract_object_body {
    my ($s, $label) = @_;
    my $open = skip_ws_comments($s, 0);
    die "$label must be a JSONC object\n" unless substr($s, $open, 1) eq "{";
    my $close = find_matching_brace($s, $open);
    my $body = substr($s, $open + 1, $close - $open - 1);
    return normalize_body($body);
}

sub normalize_body {
    my ($body) = @_;
    $body =~ s/^\s+//s;
    $body =~ s/\s+$//s;
    $body =~ s/,\s*$//s;
    return $body;
}

sub ensure_no_action_conflicts {
    my ($s, $ids) = @_;
    return unless @$ids;
    my ($open, $close) = find_top_object($s, "actions");
    return unless defined $open;
    my %keys = object_keys($s, $open, $close);
    for my $id (@$ids) {
        if ($keys{$id}) {
            die "refusing to install extension '$extension_id': "
                . "actions.$id already exists outside the managed block\n";
        }
    }
}

sub ensure_no_shortcut_conflicts {
    my ($s, $ids) = @_;
    return unless @$ids;
    my ($shortcuts_open, $shortcuts_close) = find_top_object($s, "shortcuts");
    return unless defined $shortcuts_open;
    my %direct = object_keys($s, $shortcuts_open, $shortcuts_close);
    my ($bindings_open, $bindings_close) =
        find_object_member_object($s, $shortcuts_open, $shortcuts_close, "bindings");
    my %bindings = defined $bindings_open
        ? object_keys($s, $bindings_open, $bindings_close)
        : ();
    for my $id (@$ids) {
        if ( ($direct{$id} && $id ne "bindings" && $id ne "showModifierHoldHints")
            || $bindings{$id} ) {
            die "refusing to install extension '$extension_id': "
                . "shortcuts binding '$id' already exists outside the managed block\n";
        }
    }
}

sub insert_actions_block {
    my ($s, $ext, $body) = @_;
    my $block = managed_block($ext, "actions", $body, "    ");
    my ($open, $close) = find_top_object($s, "actions");
    if (defined $open) {
        substr($s, $open + 1, 0) = $block;
        return $s;
    }
    my ($root_open, $root_close) = find_root_object($s);
    my $property = "\n  \"actions\": {" . $block . "  },\n";
    substr($s, $root_open + 1, 0) = $property;
    return $s;
}

sub insert_shortcuts_block {
    my ($s, $ext, $body) = @_;
    my $entry_block = managed_block($ext, "shortcuts-bindings", $body, "      ");
    my ($shortcuts_open, $shortcuts_close) = find_top_object($s, "shortcuts");
    if (defined $shortcuts_open) {
        my ($bindings_open, $bindings_close) =
            find_object_member_object($s, $shortcuts_open, $shortcuts_close, "bindings");
        if (defined $bindings_open) {
            substr($s, $bindings_open + 1, 0) = $entry_block;
            return $s;
        }
        my $bindings_property = "\n    \"bindings\": {" . $entry_block . "    },\n";
        substr($s, $shortcuts_open + 1, 0) = $bindings_property;
        return $s;
    }
    my ($root_open, $root_close) = find_root_object($s);
    my $property = "\n  \"shortcuts\": {\n"
        . "    \"bindings\": {" . $entry_block . "    },\n"
        . "  },\n";
    substr($s, $root_open + 1, 0) = $property;
    return $s;
}

sub managed_block {
    my ($ext, $section, $body, $indent) = @_;
    my $clean = normalize_body($body);
    return "" unless length $clean;
    my $indented = indent_body($clean, $indent);
    return "\n"
        . $indent . "// cmux-extension:$ext $section begin\n"
        . $indent . "// Managed by github.com/johnlindquist/cmux-extensions. Re-run install.sh to update or uninstall.\n"
        . $indented . ",\n"
        . $indent . "// cmux-extension:$ext $section end\n";
}

sub indent_body {
    my ($body, $indent) = @_;
    my @lines = split /\n/, $body, -1;
    return join "\n", map { length($_) ? $indent . $_ : $indent } @lines;
}

sub find_root_object {
    my ($s) = @_;
    my $i = skip_ws_comments($s, 0);
    die "cmux config root must be an object\n" unless substr($s, $i, 1) eq "{";
    my $close = find_matching_brace($s, $i);
    return ($i, $close);
}

sub find_top_object {
    my ($s, $wanted_key) = @_;
    my $len = length($s);
    my $i = 0;
    my $depth = 0;
    while ($i < $len) {
        my $c = substr($s, $i, 1);
        if ($c eq '"') {
            my ($str, $end) = parse_string_at($s, $i);
            if ($depth == 1) {
                my $j = skip_ws_comments($s, $end);
                if (substr($s, $j, 1) eq ":") {
                    $j = skip_ws_comments($s, $j + 1);
                    if ($str eq $wanted_key) {
                        die "top-level '$wanted_key' must be an object\n"
                            unless substr($s, $j, 1) eq "{";
                        my $close = find_matching_brace($s, $j);
                        return ($j, $close);
                    }
                }
            }
            $i = $end;
            next;
        }
        if (my $next = skip_comment_at($s, $i)) { $i = $next; next; }
        if ($c eq "{" || $c eq "[") { $depth++; $i++; next; }
        if ($c eq "}" || $c eq "]") { $depth--; $i++; next; }
        $i++;
    }
    return;
}

sub find_object_member_object {
    my ($s, $open, $close, $wanted_key) = @_;
    my $i = $open + 1;
    my $depth = 1;
    while ($i < $close) {
        my $c = substr($s, $i, 1);
        if ($c eq '"') {
            my ($str, $end) = parse_string_at($s, $i);
            if ($depth == 1) {
                my $j = skip_ws_comments($s, $end);
                if (substr($s, $j, 1) eq ":") {
                    $j = skip_ws_comments($s, $j + 1);
                    if ($str eq $wanted_key) {
                        die "object member '$wanted_key' must be an object\n"
                            unless substr($s, $j, 1) eq "{";
                        my $member_close = find_matching_brace($s, $j);
                        return ($j, $member_close);
                    }
                }
            }
            $i = $end;
            next;
        }
        if (my $next = skip_comment_at($s, $i)) { $i = $next; next; }
        if ($c eq "{" || $c eq "[") { $depth++; $i++; next; }
        if ($c eq "}" || $c eq "]") { $depth--; $i++; next; }
        $i++;
    }
    return;
}

sub object_keys {
    my ($s, $open, $close) = @_;
    my %keys;
    my $i = $open + 1;
    my $depth = 1;
    while ($i < $close) {
        my $c = substr($s, $i, 1);
        if ($c eq '"') {
            my ($str, $end) = parse_string_at($s, $i);
            if ($depth == 1) {
                my $j = skip_ws_comments($s, $end);
                if (substr($s, $j, 1) eq ":") {
                    $keys{$str} = 1;
                }
            }
            $i = $end;
            next;
        }
        if (my $next = skip_comment_at($s, $i)) { $i = $next; next; }
        if ($c eq "{" || $c eq "[") { $depth++; $i++; next; }
        if ($c eq "}" || $c eq "]") { $depth--; $i++; next; }
        $i++;
    }
    return %keys;
}

sub find_matching_brace {
    my ($s, $open) = @_;
    die "expected object open brace\n" unless substr($s, $open, 1) eq "{";
    my $len = length($s);
    my $i = $open;
    my $depth = 0;
    while ($i < $len) {
        my $c = substr($s, $i, 1);
        if ($c eq '"') {
            my (undef, $end) = parse_string_at($s, $i);
            $i = $end;
            next;
        }
        if (my $next = skip_comment_at($s, $i)) { $i = $next; next; }
        if ($c eq "{") { $depth++; $i++; next; }
        if ($c eq "}") {
            $depth--;
            return $i if $depth == 0;
            $i++;
            next;
        }
        $i++;
    }
    die "unclosed object brace\n";
}

sub skip_ws_comments {
    my ($s, $i) = @_;
    my $len = length($s);
    while ($i < $len) {
        my $c = substr($s, $i, 1);
        if ($c =~ /\s/) { $i++; next; }
        if (my $next = skip_comment_at($s, $i)) { $i = $next; next; }
        last;
    }
    return $i;
}

sub skip_comment_at {
    my ($s, $i) = @_;
    return 0 unless substr($s, $i, 1) eq "/";
    my $next = substr($s, $i + 1, 1);
    if ($next eq "/") {
        my $nl = index($s, "\n", $i + 2);
        return length($s) if $nl < 0;
        return $nl + 1;
    }
    if ($next eq "*") {
        my $end = index($s, "*/", $i + 2);
        die "unclosed block comment\n" if $end < 0;
        return $end + 2;
    }
    return 0;
}

sub parse_string_at {
    my ($s, $i) = @_;
    die "expected string\n" unless substr($s, $i, 1) eq '"';
    my $len = length($s);
    my $j = $i + 1;
    my $out = "";
    while ($j < $len) {
        my $c = substr($s, $j, 1);
        if ($c eq "\\") {
            my $escaped = substr($s, $j + 1, 1);
            $out .= $escaped;
            $j += 2;
            next;
        }
        if ($c eq '"') {
            return ($out, $j + 1);
        }
        $out .= $c;
        $j++;
    }
    die "unclosed string\n";
}
