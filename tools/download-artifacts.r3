Rebol [
	title:   "Download GitHub repository artifacts"
	purpose: "Download existing artifacts from a given repository"
	usage:   {rebol3 download-artifacts.r3 <owner/from-repo> [--since <date>]}
	note:    {Token rights needed: public_repo}
	needs:   3.22.14 ;; Necessary Rebol fixes related to TLS redirection
]

;system/options/quiet: false
;system/options/log/http: 2
;system/schemes/tls/set-verbose 0
gh: import 'github

probe get-env "GITHUB_TOKEN"

since: 1-1-2000
args: any [system/options/args []]
? args
unless all [
	repo: attempt [split args/1 #"/"]
	any [
		none? args/2
		all [
			args/2 = "--since"
			since: attempt [to-date args/3]
		]
	]
][
	print system/script/header/usage
	quit/return 1
]

try/with [make-dir/deep output: dirize ajoin [%artifacts/ repo/1 #"/" repo/2]][
	print [as-purple "Failed to create aotput directory:" as-red output]
	quit/return 2
]

print ["Downloading artifacts from" as-green repo "since" as-green since]
failed: copy []
downloaded: 0

github-repo :repo
res: github-get/artifacts
print ["Total number of artifacts:" length? res]
attempt [save %artifacts.reb res]
foreach a res [
	if any [
		a/expired
		not attempt [date: to-date a/updated_at]
		date < since
	][	continue ]
	prin LF
	print ["Name:    " a/name]
	print ["Size:    " a/size_in_bytes]
	print ["Date:    " date]
	print ["Digest:  " a/digest]
	print ["Download:" a/archive_download_url]
	try/with [
		out: rejoin [output a/name %.zip]
		if exists? out [
			;modify out 'created date
			print ["File already exists:" as-green out]
			continue
		]
		hdr: gh/rest/*header
		url: as url! a/archive_download_url
		data: write :url reduce ['GET :hdr]
		probe sha: enbase/flat checksum data 'sha256 16
		either parse a/digest ["sha256:" sha end][
			unless exists?
			write  data
			++ downloaded
		][
			print [as-purple "Digest validation failed! SHA:" as-red sha]
		]
	][
		sys/log/error 'REBOL system/state/last-error
		print [as-purple "Failed to download artifact:" as-red url]
		append failed url
	]
]

print [as-green "Downloaded artifacts:" downloaded]
unless empty? failed [
	print [as-purple "Faild to download:" mold new-line/all failed true]
]
