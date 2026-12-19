Rebol [
	title:   "Create a release draft from the last successful workflow run"
	purpose: {Downloads artifacts of the last successful run and uploads their files to a new draft release}
	usage:   {Usage: rebol3 release-from-run.r3 <owner/repo> <workflow.yml> (<tag> | --download-only) [options]

Options:
  --branch name     Branch of the workflow run (default: main)
  --name title      Release name (default: the tag)
  --notes text      Release notes
  --prerelease      Mark the release as a prerelease
  --skip pattern    Leave out artifacts matching the pattern (* and ? wildcards, repeatable)
  --out dir         Store the downloaded files in this folder
  --download-only   Only store the files (default folder: artifacts-<run-id>)}
]
system/options/quiet: false
import 'github

args: any [system/options/args []]
if 2 > length? args [
	print system/script/header/usage
	quit/return 1
]
repo:       args/1
workflow:   args/2
tag:        none
branch:     "main"
name:       none
notes:      none
prerelease: false
skip-patterns: copy []
out-dir:    none
download-only: false
parse skip args 2 [any [
	  "--branch" set branch string!
	| "--name"   set name string!
	| "--notes"  set notes string!
	| "--prerelease" (prerelease: true)
	| "--skip"   set arg string! (append skip-patterns arg)
	| "--out"    set arg string! (out-dir: dirize to-rebol-file arg)
	| "--download-only" (download-only: true)
	| set arg string! (
		either all [none? tag  #"-" <> first arg][tag: arg][
			print ["Unknown option:" arg]
			quit/return 1
		]
	)
]]
unless any [tag download-only][
	print "Missing release tag (or use --download-only)"
	print system/script/header/usage
	quit/return 1
]

;;-- Output helpers
status: func["Redraws the bottom status line" text [string!]][
	prin ajoin ["^M^[[K" text]
]
say: func["Prints a line above the status line" value][
	prin "^M^[[K"
	print value
]
size-of: func["Formats a byte count" n [integer!]][
	case [
		n < 1024    [ajoin [n " B"]]
		n < 1048576 [ajoin [round/to n / 1024 0.1 " kB"]]
		'else       [ajoin [round/to n / 1048576 0.1 " MB"]]
	]
]
took: func["Returns time elapsed since a moment" start [date!]][
	round/to difference now/precise start 0:0:0.1
]
skipped?: func[
	"Returns true when a name matches any --skip pattern (* and ? wildcards)"
	name [string!]
	/local m
][
	foreach p skip-patterns [
		if all [m: find/any/match/tail name p  tail? m][return true]
	]
	false
]
fail-with: func["Prints an error and quits" value][
	say [as-red value]
	quit/return 1
]
start: now/precise

github-repo split repo #"/"

;;-- Find the run
status ajoin ["Looking for the last successful run of " workflow " on " branch "..."]
unless run: github-get/last-successful-run/branch workflow branch [
	fail-with ajoin ["No successful run of " workflow " on " branch]
]
say ajoin ["Run:       " as-yellow run/id " " run/display_title]
say ajoin ["           commit " copy/part run/head_sha 7 ", " run/created_at]
say ajoin ["           " run/html_url]
if all [download-only none? out-dir][out-dir: to file! ajoin ["artifacts-" run/id "/"]]

status "Listing artifacts..."
artifacts: github-get/run-artifacts run/id
skipped: copy []
remove-each a artifacts [if skipped? a/name [append skipped a/name  true]]
unless empty? skipped [
	say ajoin ["Skipped:   " as-gray combine/with skipped ", "]
]
if empty? artifacts [fail-with "The run has no artifacts (left)."]
total: 0
foreach a artifacts [
	if a/expired [fail-with ajoin ["Artifact expired: " a/name]]
	total: total + a/size_in_bytes
]
say ajoin ["Artifacts: " length? artifacts " (" size-of total ")"]
if out-dir [make-dir/deep out-dir]

;;-- Download artifacts and extract their files (asset name -> data)
files: make map! 16
n: 0
foreach a artifacts [
	n: n + 1
	t: now/precise
	status ajoin [
		"[" n "/" length? artifacts "] downloading " as-yellow a/name
		" (" size-of a/size_in_bytes ")..."
	]
	count: 0
	foreach [file info] decode 'zip github-get/artifact a/id [
		if binary? info/2 [ ;; directories (and empty files) have no data
			asset: second split-path file
			if files/:asset [
				fail-with ajoin ["Duplicate asset name: " asset " in artifact: " a/name
					" (use --skip to leave out an artifact)"]
			]
			files/:asset: info/2
			if out-dir [write out-dir/:asset info/2]
			count: count + 1
		]
	]
	say ajoin [
		"[" n "/" length? artifacts "] " as-yellow a/name
		" " size-of a/size_in_bytes " -> " count " file(s) " as-gray took t
	]
]

total: 0
foreach [asset data] files [total: total + length? data]
say ajoin [LF either download-only ["Files: "]["Files to upload: "] length? files " (" size-of total ")"]
if out-dir [say ajoin ["Stored in: " to-local-file clean-path out-dir]]
foreach [asset data] files [
	say ajoin ["  " pad form asset 40 size-of length? data]
]
if download-only [
	say ajoin [LF "Done in " took start]
	quit
]

;;-- Create the release draft on the run's commit
status "Creating release draft..."
release: github-post/release tag run/head_sha any [name tag] notes true prerelease
say ajoin [LF "Release draft: " as-yellow release/html_url]

;;-- Upload the files
n: 0
foreach [asset data] files [
	n: n + 1
	t: now/precise
	status ajoin [
		"[" n "/" length? files "] uploading " as-yellow asset
		" (" size-of length? data ")..."
	]
	github-post/release-asset release/id asset data
	say ajoin [
		"[" n "/" length? files "] " as-yellow asset " " size-of length? data
		" " as-gray took t
	]
]
say ajoin [LF "Done in " took start ". Review and publish the draft: " release/html_url]