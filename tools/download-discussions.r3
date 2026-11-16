Rebol [
	title:   "Download GitHub discussions with all comments and replies"
	purpose: "Saves each discussion (description, comments, replies) as a Markdown file"
	usage:   {rebol3 download-discussions.r3 <owner/repo> [target-dir] [--category name] [--id N[,N...]]...}
]

import 'github

args: any [system/options/args []]
if empty? args [
	print system/script/header/usage
	quit/return 1
]
repo:     split args/1 #"/"
ids:      none
dir:      none
category: none
parse next args [any [
	  "--category" set category string!
	| "--id" set v string! (
		foreach x split v #"," [append any [ids ids: copy []] to integer! x]
	)
	| set d string! (dir: d)
]]
dir: dirize to file! any [dir  ajoin ["discussions-" repo/2]]
make-dir/deep dir

reply-fields: {createdAt body author { login }}

comment-fields: replace {
            id isAnswer createdAt body
            author { login }
            replies(first:50) {
              pageInfo { endCursor hasNextPage }
              nodes { #REPLY# }
            }} "#REPLY#" reply-fields

discussion-fields: replace {
          number title url body createdAt closed closedAt
          author { login }
          category { name }
          comments(first:50) {
            pageInfo { endCursor hasNextPage }
            nodes { #COMMENT# }
          }} "#COMMENT#" comment-fields

discussions-query: replace {
  query($owner:String!,$repo:String!,$after:String,$category:ID) {
    repository(owner:$owner, name:$repo) {
      discussions(first:20, after:$after, categoryId:$category, orderBy:{field:CREATED_AT, direction:ASC}) {
        totalCount
        pageInfo { endCursor hasNextPage }
        nodes { #FIELDS# }
} } }} "#FIELDS#" discussion-fields

discussion-query: replace {
  query($owner:String!,$repo:String!,$number:Int!) {
    repository(owner:$owner, name:$repo) {
      discussion(number:$number) { #FIELDS# }
} }} "#FIELDS#" discussion-fields

comments-query: replace {
  query($owner:String!,$repo:String!,$number:Int!,$after:String) {
    repository(owner:$owner, name:$repo) {
      discussion(number:$number) {
        comments(first:50, after:$after) {
          pageInfo { endCursor hasNextPage }
          nodes { #COMMENT# }
} } } }} "#COMMENT#" comment-fields

replies-query: replace {
  query($id:ID!,$after:String) {
    node(id:$id) {
      ... on DiscussionComment {
        replies(first:100, after:$after) {
          pageInfo { endCursor hasNextPage }
          nodes { #REPLY# }
} } } }} "#REPLY#" reply-fields

categories-query: {
  query($owner:String!,$repo:String!) {
    repository(owner:$owner, name:$repo) {
      discussionCategories(first:50) { nodes { id name } }
} }}

login-of: func[
	"Returns the author's login (deleted users are shown as ghost)"
	node [map!]
][
	any [all [map? node/author  node/author/login] "ghost"]
]

quoted: func[
	"Prefixes every line of a text with the Markdown quote marker"
	text [string! none!]
][
	ajoin ["> " replace/all copy any [text ""] LF "^/> "]
]

all-replies: func[
	"Returns all replies of a discussion comment"
	comment [map!]
	/local replies page res
][
	replies: copy comment/replies/nodes
	page: comment/replies/pageInfo
	while [page/hasNextPage][
		res: github-query replies-query compose #[id: (comment/id) after: (page/endCursor)]
		page: res/data/node/replies
		append replies page/nodes
		page: page/pageInfo
	]
	replies
]

all-comments: func[
	"Returns all comments of a discussion, each with all its replies"
	discussion [map!]
	/local comments page res
][
	comments: copy discussion/comments/nodes
	page: discussion/comments/pageInfo
	while [page/hasNextPage][
		res: github-query comments-query compose #[
			owner: (repo/1) repo: (repo/2) number: (discussion/number) after: (page/endCursor)
		]
		page: res/data/repository/discussion/comments
		append comments page/nodes
		page: page/pageInfo
	]
	foreach c comments [c/replies/nodes: all-replies c]
	comments
]

to-markdown: func[
	"Formats a discussion with all its comments and replies as Markdown"
	discussion [map!]
	comments   [block!]
	/local out
][
	out: make string! 8000
	append out ajoin [
		"# #" discussion/number " " discussion/title LF LF
		"- URL: " discussion/url LF
		"- Category: " discussion/category/name LF
		"- Author: " login-of discussion LF
		"- Created: " discussion/createdAt LF
		"- State: " either discussion/closed [ajoin ["CLOSED (" discussion/closedAt ")"]]["OPEN"] LF
		LF any [discussion/body ""] LF
	]
	foreach c comments [
		append out ajoin [
			LF "---" LF LF
			"**" login-of c "** commented on " c/createdAt
			if c/isAnswer " (marked as answer)" ":" LF LF
			any [c/body ""] LF
		]
		foreach r c/replies/nodes [
			append out ajoin [
				LF "> **" login-of r "** replied on " r/createdAt ":" LF ">" LF
				quoted r/body LF
			]
		]
	]
	out
]

save-discussion: func[
	"Fetches all comments and replies of a discussion and saves it as Markdown"
	discussion [map!]
][
	write join dir ajoin [discussion/number %.md] to-markdown discussion all-comments discussion
]

n: 0
either ids [
	;;-- Selected discussions (category filter doesn't apply)
	print ["Discussions:" mold ids]
	prin "^/Downloading discussions: 0"
	foreach id ids [
		res: github-query discussion-query compose #[owner: (repo/1) repo: (repo/2) number: (id)]
		either discussion: attempt [res/data/repository/discussion][
			save-discussion discussion
			prin ajoin ["^M^[[KDownloading discussions: " as-yellow n: n + 1 "/" length? ids]
		][
			print [LF as-red "Discussion not found:" id]
		]
	]
][
	;;-- All discussions, optionally in one category
	category-id: none
	if category [
		res: github-query categories-query compose #[owner: (repo/1) repo: (repo/2)]
		foreach c res/data/repository/discussionCategories/nodes [
			if c/name = category [category-id: c/id]
		]
		unless category-id [
			print as-red ["Unknown category:" category]
			print ["Available:" mold collect [
				foreach c res/data/repository/discussionCategories/nodes [keep c/name]
			]]
			quit/return 1
		]
		print ["Only category:" category]
	]
	vars: compose #[owner: (repo/1) repo: (repo/2) category: (category-id)]
	prin "^/Downloading discussions: 0"
	forever [
		res: github-query discussions-query vars
		unless page: attempt [res/data/repository/discussions][
			print [LF as-red "Repository not found (or discussions disabled):" args/1]
			quit/return 1
		]
		foreach discussion page/nodes [
			save-discussion discussion
			prin ajoin ["^M^[[KDownloading discussions: " as-yellow n: n + 1 "/" page/totalCount]
		]
		unless page/pageInfo/hasNextPage [break]
		vars/after: page/pageInfo/endCursor
	]
]
print ["^/Saved" n "discussions to:" to-local-file clean-path dir]