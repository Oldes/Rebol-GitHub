Rebol [
	title:   "Create a release draft from the last successful workflow run"
	purpose: {Downloads artifacts of the last successful run and uploads their files to a new draft release}
	usage:   {rebol3 release-from-run.r3 <owner/repo> <workflow.yml> <tag> [--branch name] [--name title] [--notes text] [--prerelease]}
]

import 'github

args: any [system/options/args []]
if 3 > length? args [
	print system/script/header/usage
	quit/return 1
]
repo:       args/1
workflow:   args/2
tag:        args/3
branch:     "main"
name:       none
notes:      none
prerelease: false
parse skip args 3 [any [
	  "--branch" set branch string!
	| "--name"   set name string!
	| "--notes"  set notes string!
	| "--prerelease" (prerelease: true)
	| set arg string! (print ["Unknown option:" arg] quit/return 1)
]]

github-repo split repo #"/"

;;-- Find the run
print ["Workflow:" workflow "branch:" branch]
unless run: github-get/last-successful-run/branch workflow branch [
	print as-red "No successful run found."
	quit/return 1
]
print ["Run:" run/id "commit:" copy/part run/head_sha 7 run/html_url]

artifacts: github-get/run-artifacts run/id
if empty? artifacts [
	print as-red "The run has no artifacts."
	quit/return 1
]
foreach a artifacts [
	if a/expired [
		print [as-red "Artifact expired:" a/name]
		quit/return 1
	]
]

;;-- Download artifacts and extract their files (asset name -> data)
files: make map! 16
foreach a artifacts [
	prin ajoin ["^M^[[KDownloading artifact: " as-yellow a/name " (" a/size_in_bytes " bytes)"]
	foreach [file info] decode 'zip github-get/artifact a/id [
		if binary? info/2 [ ;; directories (and empty files) have no data
			asset: second split-path file
			if files/:asset [
				print [LF as-red "Duplicate asset name:" asset "in artifact:" a/name]
				quit/return 1
			]
			files/:asset: info/2
		]
	]
]
print ["^M^[[KFiles to upload:" length? files]
foreach [asset data] files [print ["  " asset length? data "bytes"]]

;;-- Create the release draft on the run's commit
release: github-post/release tag run/head_sha any [name tag] notes true prerelease
print ["Release draft:" release/html_url]

;;-- Upload the files
n: 0
foreach [asset data] files [
	prin ajoin ["^M^[[KUploading [" n: n + 1 "/" length? files "] " as-yellow asset]
	github-post/release-asset release/id asset data
]
print ajoin ["^M^[[KUploaded " n " files. Review and publish the draft: " release/html_url]