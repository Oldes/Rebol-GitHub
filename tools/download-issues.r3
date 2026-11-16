Rebol [
	title:   "Download GitHub issues with all comments"
	purpose: "Saves each issue (description + all comments) as a Markdown file"
	usage:   {rebol3 download-issues.r3 <owner/repo> [target-dir] [--label name]... [--closed | --all] [--id N[,N...]]...}
]

import 'github

args: any [system/options/args []]
if empty? args [
	print system/script/header/usage
	quit/return 1
]
repo:   split args/1 #"/"
labels: none
ids:    none
dir:    none
states: ["OPEN"]
parse next args [any [
	  "--label" set l string! (append any [labels labels: copy []] l)
	| "--closed" (states: ["CLOSED"])
	| "--all"    (states: ["OPEN" "CLOSED"])
	| "--id" set v string! (
		foreach x split v #"," [append any [ids ids: copy []] to integer! x]
	)
	| set d string! (dir: d)
]]
dir: dirize to file! any [dir  ajoin ["issues-" repo/2]]
make-dir/deep dir

issue-fields: {
          number title url body createdAt state closedAt
          author { login }
          labels(first:20) { nodes { name } }
          comments(first:100) {
            pageInfo { endCursor hasNextPage }
            nodes { author { login } createdAt body }
          }}

issues-query: replace {
  query($owner:String!,$repo:String!,$after:String,$labels:[String!],$states:[IssueState!]) {
    repository(owner:$owner, name:$repo) {
      issues(first:50, after:$after, states:$states, labels:$labels, orderBy:{field:CREATED_AT, direction:ASC}) {
        totalCount
        pageInfo { endCursor hasNextPage }
        nodes { #FIELDS# }
} } }} "#FIELDS#" issue-fields

issue-query: replace {
  query($owner:String!,$repo:String!,$number:Int!) {
    repository(owner:$owner, name:$repo) {
      issue(number:$number) { #FIELDS# }
} }} "#FIELDS#" issue-fields

comments-query: {
  query($owner:String!,$repo:String!,$number:Int!,$after:String) {
    repository(owner:$owner, name:$repo) {
      issue(number:$number) {
        comments(first:100, after:$after) {
          pageInfo { endCursor hasNextPage }
          nodes { author { login } createdAt body }
} } } }}

login-of: func[
	"Returns the author's login (deleted users are shown as ghost)"
	node [map!]
][
	any [all [map? node/author  node/author/login] "ghost"]
]

to-markdown: func[
	"Formats an issue with all its comments as Markdown"
	issue    [map!]
	comments [block!]
	/local out labels
][
	labels: copy ""
	foreach l issue/labels/nodes [append labels ajoin [if not empty? labels ", " l/name]]
	out: make string! 4000
	append out ajoin [
		"# #" issue/number " " issue/title LF LF
		"- URL: " issue/url LF
		"- Author: " login-of issue LF
		"- Created: " issue/createdAt LF
		"- State: " issue/state if issue/closedAt [ajoin [" (" issue/closedAt ")"]] LF
		if not empty? labels [ajoin ["- Labels: " labels LF]]
		LF any [issue/body ""] LF
	]
	foreach c comments [
		append out ajoin [
			LF "---" LF LF
			"**" login-of c "** commented on " c/createdAt ":" LF LF
			any [c/body ""] LF
		]
	]
	out
]

save-issue: func[
	"Fetches the remaining comments of an issue and saves it as Markdown"
	issue [map!]
	/local comments cpage res
][
	comments: copy issue/comments/nodes
	cpage: issue/comments/pageInfo
	while [cpage/hasNextPage][
		res: github-query comments-query compose #[
			owner: (repo/1) repo: (repo/2) number: (issue/number) after: (cpage/endCursor)
		]
		cpage: res/data/repository/issue/comments
		append comments cpage/nodes
		cpage: cpage/pageInfo
	]
	write join dir ajoin [issue/number %.md] to-markdown issue comments
]

n: 0
either ids [
	;;-- Selected issues (any state; label/state filters don't apply)
	print ["Issues:" mold ids]
	prin "^/Downloading issues: 0"
	foreach id ids [
		res: github-query issue-query compose #[owner: (repo/1) repo: (repo/2) number: (id)]
		either issue: attempt [res/data/repository/issue][
			save-issue issue
			prin ajoin ["^M^[[KDownloading issues: " as-yellow n: n + 1 "/" length? ids]
		][
			print [LF as-red "Issue not found (or is a pull request):" id]
		]
	]
][
	;;-- All issues matching the state and label filters
	print ["Issue states:" mold states]
	if labels [print ["Only issues with label(s):" mold labels]]
	vars: compose #[owner: (repo/1) repo: (repo/2) labels: (labels) states: (states)]
	prin "^/Downloading issues: 0"
	forever [
		res: github-query issues-query vars
		unless page: attempt [res/data/repository/issues][
			print [LF as-red "Repository not found:" args/1]
			quit/return 1
		]
		foreach issue page/nodes [
			save-issue issue
			prin ajoin ["^M^[[KDownloading issues: " as-yellow n: n + 1 "/" page/totalCount]
		]
		unless page/pageInfo/hasNextPage [break]
		vars/after: page/pageInfo/endCursor
	]
]
print ["^/Saved" n "issues to:" to-local-file clean-path dir]