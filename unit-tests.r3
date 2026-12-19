Rebol [
	title: "Rebol/GitHub offline unit tests"
	needs: [json]
]

;;=============================================================================
;; Minimal self-contained harness
;;=============================================================================

test-count: 0
fail-count: 0
skip-count: 0
failed: copy []

group: func ["Starts a named group of tests" name [string!]][
	print ajoin [lf as-yellow "== " as-yellow name]
]

;; NOTE: plain `func` with explicit locals - `function` would collect the
;; counter set-words as locals and the totals would never move.
;;
;; A test block must EVALUATE to true; anything else counts as a failure and
;; is printed as the detail, so a check can hand back a string saying what
;; went wrong. Never use `return` inside one - it would return from
;; `--test--` itself and the result would never be counted.
--test--: func [
	"Passes when the code block evaluates to true"
	name [string!]
	code [block!]
	/local result
][
	test-count: test-count + 1
	result: try code
	case [
		error? :result [
			fail-count: fail-count + 1
			append failed name
			print [as-red "[FAIL]" name]
			print [as-red "      " mold/flat :result]
		]
		:result = true [
			print [as-green "[ ok ]" name]
		]
		true [
			fail-count: fail-count + 1
			append failed name
			print [as-red "[FAIL]" name "=>" mold/flat/part :result 60]
		]
	]
	:result
]

--skip--: func ["Counts a test which cannot run here" name [string!]][
	skip-count: skip-count + 1
	print [as-purple "[skip]" name]
]

--rejects--: func [
	"Checks that the code is refused with an error"
	label [string!]
	code  [block!]
][
	--test-- ajoin [label " is refused"] compose/only [error? try (code)]
]

;; Compares a result with what it should be and hands back the actual value
;; when they differ, so the failure line shows it.
is?: func ["Compares a value with the expected one" value expected][
	any [value == expected  ajoin ["got " mold/flat/part value 60]]
]

summary: does [
	print ajoin [lf as-yellow "-----------------------------------------------------------------------------"]
	print [
		"tests:" test-count
		as-green ajoin ["passed: " test-count - fail-count - skip-count]
		either fail-count > 0 [as-red ajoin ["failed: " fail-count]][ajoin ["failed: " fail-count]]
		as-purple ajoin ["skipped: " skip-count]
	]
	if fail-count > 0 [
		print as-red ajoin ["^/Failed tests:^/  " mold/flat failed]
	]
	print ""
	quit/return either fail-count > 0 [1][0]
]

;;=============================================================================
;; Setup: REST layer only, HTTP mocked
;;=============================================================================

do %compatibility.reb
do %github-auth.reb
do %github-rest.reb
do %github-graphql.reb
real-do:     :rest/*do
real-header: :rest/*header
real-user's:  :user's


with-auth: func[
	"Evaluates code with a mocked user token and GITHUB_TOKEN env value"
	user-token [string! none!]
	env-token  [string! none!]
	code [block!]
	/local saved-users saved-env result
][
	saved-users: :user's
	saved-env: get-env "GITHUB_TOKEN"
	user's: func['field][if field == 'github-token [user-token]]
	set-env "GITHUB_TOKEN" env-token
	result: try code
	user's: :saved-users
	set-env "GITHUB_TOKEN" saved-env
	result
]

group "token"

--test-- "token from user data" [
	is? with-auth "token U" none [*token] "token U"
]
--test-- "GITHUB_TOKEN fallback" [
	is? with-auth none "E" [*token] "Bearer E"
]
--test-- "user data wins over env" [
	is? with-auth "token U" "E" [*token] "token U"
]
--test-- "empty GITHUB_TOKEN is ignored" [
	e: with-auth none "" [*token]
	error? e
]
--test-- "missing token raises" [
	e: with-auth none none [*token]
	all [error? e  did find form e "github-token"]
]



undocumented: func[
	"Returns names of functions without a docstring"
	ctx [object!]
	/local out f
][
	out: copy []
	foreach w words-of ctx [
		if all [any-function? f: get in ctx w  not string? first spec-of :f][append out w]
	]
	out
]

group "docstrings"

--test-- "REST functions are documented" [
	bad: copy []
	foreach o reduce [rest rest/get rest/post rest/edit rest/run][
		append bad undocumented o
	]
	any [empty? bad  bad]
]
--test-- "GraphQL functions are documented" [
	bad: undocumented graphql
	any [empty? bad  bad]
]

rest/use-repo "Oldes" "Rebol3"

;; Mock the HTTP layer: return what would be sent instead of sending it
rest/*do: mock-do: func[method path data][
	reduce [method either block? path [ajoin path][path] data]
]
mock-user's: func['field][if field == 'github-token ["token T"]]


;;=============================================================================

group "post/issue"

--test-- "single label becomes block" [
	r: rest/post/issue #[title: "T" labels: "bug"]
	is? r/3/labels ["bug"]
]
--test-- "label block is kept" [
	r: rest/post/issue #[title: "T" labels: ["bug" "test"]]
	is? r/3/labels ["bug" "test"]
]
--test-- "no labels key is not added" [
	r: rest/post/issue #[title: "T"]
	is? r/3/labels none
]
--test-- "method and path" [
	r: rest/post/issue #[title: "T"]
	is? reduce [r/1 r/2] [POST %repos/Oldes/Rebol3/issues]
]
--test-- "ref! label becomes block" [
	r: rest/post/issue #[title: "T" labels: @bug]
	is? r/3/labels [@bug]
]
--test-- "ref! label serializes as JSON string" [
	r: rest/post/issue #[title: "T" labels: @bug]
	is? to-json r/3/labels {["bug"]}
]
--test-- "caller's map is not modified" [
	m: #[title: "T" labels: "bug"]
	rest/post/issue m
	is? m/labels "bug"
]

group "post/release"

--test-- "body is sent" [
	r: rest/post/release "v1" "master" "Name" "Notes" false true
	is? r/3/body "Notes"
]
--test-- "none body is omitted" [
	r: rest/post/release "v1" "master" "Name" none false true
	not find words-of r/3 'body
]
--test-- "other fields" [
	r: rest/post/release "v1" "master" "Name" "Notes" false true
	is? reduce [r/3/tag_name r/3/target_commitish r/3/name r/3/draft r/3/prerelease]
	    reduce ["v1" "master" "Name" false true]
]
--test-- "method and path" [
	r: rest/post/release "v1" "master" "Name" none false false
	is? reduce [r/1 r/2] [POST %repos/Oldes/Rebol3/releases]
]


group "post/issue-label"

--test-- "string label" [
	r: rest/post/issue-label 1 "bug"
	is? r/3/labels ["bug"]
]
--test-- "ref! label" [
	r: rest/post/issue-label 1 @bug
	is? r/3/labels [@bug]
]
--test-- "block of labels" [
	r: rest/post/issue-label 1 ["bug" "test"]
	is? r/3/labels ["bug" "test"]
]
--test-- "method and path" [
	r: rest/post/issue-label 42 "bug"
	is? reduce [r/1 r/2] [POST %repos/Oldes/Rebol3/issues/42/labels]
]


group "*next-page"

;; HTTP mocks
requests: copy []
rest/*header: does [#[Authorization: "token TEST"]]
rest/*send: func[url request][
	append/only requests reduce [url request]
	reduce [200 #[Content-Type: "application/json"] copy {{"page":2}}]
]
link-next: {<https://api.github.com/x?page=2>; rel="next", <https://api.github.com/x?page=9>; rel="last"}

--test-- "follows next link with auth header" [
	clear requests
	rest/response: reduce [200 compose #[link: (link-next)] ""]
	rest/*next-page
	is? reduce [requests/1/1 requests/1/2/1 requests/1/2/2/Authorization]
	    reduce [https://api.github.com/x?page=2 'GET "token TEST"]
]
--test-- "returns next page body" [
	rest/response: reduce [200 compose #[link: (link-next)] ""]
	r: rest/*next-page
	is? r/page 2
]
--test-- "no next link, no request" [
	clear requests
	rest/response: reduce [200 #[link: {<https://api.github.com/x?page=1>; rel="prev"}] ""]
	is? reduce [rest/*next-page length? requests] [#(none) 0]
]


group "*do 202 retry"

rest/*do: :real-do
rest/retry-delay: 0
statuses: copy []
rest/*send: func[url request][
	append/only requests reduce [url request]
	reduce [any [take statuses 200] #[] copy ""]
]

--test-- "no retry on 200" [
	clear requests  clear statuses
	rest/*do 'GET %x none
	is? length? requests 1
]
--test-- "retries on 202 until 200" [
	clear requests  append clear statuses [202 202 200]
	rest/*do 'GET %x none
	is? length? requests 3
]
--test-- "gives up after max-attempts" [
	clear requests  append clear statuses [202 202 202 202 202]
	rest/max-attempts: 3
	rest/*do 'GET %x none
	rest/max-attempts: 10
	is? reduce [length? requests rest/response/1] [3 202]
]


group "get/artifacts"

;; Mock serving 3 pages, each with 2 artifacts numbered by the page
rest/*send: func[url request /local n][
	append/only requests reduce [url request]
	n: length? requests
	reduce [
		200
		compose #[
			Content-Type: "application/json"
			link: (either n < 3 [ajoin [{<https://api.github.com/p} 1 + n {>; rel="next"}]][""])
		]
		to-json compose #[artifacts: (array/initial 2 n)]
	]
]

--test-- "all pages without limit" [
	clear requests
	is? rest/get/artifacts [1 1 2 2 3 3]
]
--test-- "per_page is capped at 100" [
	clear requests
	rest/get/artifacts/part 500
	did find form requests/1/1 "per_page=100"
]
--test-- "limit satisfied by first page, no more requests" [
	clear requests
	r: rest/get/artifacts/part 2
	is? reduce [r length? requests] [[1 1] 1]
]
--test-- "limit trims across pages" [
	clear requests
	r: rest/get/artifacts/part 3
	is? reduce [r length? requests] [[1 1 2] 2]
]


group "*header"

--test-- "auth headers without X-OAuth-Scopes" [
	h: with-auth "token T" none [real-header]
	all [
		map? h
		h/Authorization == "token T"
		none? select h 'X-OAuth-Scopes
	]
]
--test-- "missing token raises" [
	e: with-auth none none [real-header]
	all [error? e  did find form e "github-token"]
]

--test-- "all request headers are set" [
	h: with-auth "token T" none [real-header]
	all [
		h/Authorization == "token T"
		h/Accept == "application/vnd.github+json"
		h/X-GitHub-Api-Version == "2022-11-28"
	]
]


group "run/workflow"
rest/*do: :mock-do

--test-- "default ref is master" [
	r: rest/run/workflow "main.yml"
	is? r/3/ref @main
]
--test-- "/ref sets the branch" [
	r: rest/run/workflow/ref "main.yml" "master"
	is? r/3/ref "master"
]
--test-- "/ref accepts ref!" [
	r: rest/run/workflow/ref "main.yml" @dev
	is? to-json r/3 {{"ref":"dev","inputs":{}}}
]
--test-- "method and path" [
	r: rest/run/workflow 123
	is? reduce [r/1 r/2] [POST %repos/Oldes/Rebol3/actions/workflows/123/dispatches]
]
--test-- "no inputs sends empty map" [
	r: rest/run/workflow "main.yml"
	all [map? r/3/inputs  empty? r/3/inputs]
]
--test-- "/with sends inputs" [
	r: rest/run/workflow/with "main.yml" #[level: "debug"]
	is? r/3/inputs/level "debug"
]
--test-- "/ref and /with together" [
	r: rest/run/workflow/ref/with "main.yml" "dev" #[level: "debug"]
	is? reduce [r/3/ref r/3/inputs/level] ["dev" "debug"]
]


group "post/markdown"
rest/*do: :mock-do

--test-- "path! context is sent as string" [
	r: rest/post/markdown/context "x" 'Oldes/Rebol3
	is? r/3/context "Oldes/Rebol3"
]
--test-- "string context" [
	r: rest/post/markdown/context "x" "Oldes/Rebol3"
	is? reduce [r/3/context r/3/mode] ["Oldes/Rebol3" "gfm"]
]
--test-- "no context, no mode" [
	r: rest/post/markdown "x"
	all [none? r/3/context  none? r/3/mode]
]
--test-- "method and path" [
	r: rest/post/markdown "x"
	is? reduce [r/1 r/2] [POST %markdown]
]


group "get/pages"

rest/*do: :mock-do

--test-- "method and path" [
	r: rest/get/pages
	is? reduce [r/1 r/2 r/3] [GET %repos/Oldes/Rebol3/pages #(none)]
]


group "REST errors"

rest/*do: :real-do
status: 200
body: none
rest/*send: func[url request][
	reduce [status #[Content-Type: "application/json"] copy body]
]

--test-- "4xx raises error with GitHub message" [
	status: 404  body: {{"message":"Not Found"}}
	e: try [rest/get/pages]
	all [error? e  did find form e "Not Found"]
]
--test-- "5xx raises error" [
	status: 500  body: {{"message":"Server Error"}}
	error? try [rest/get/pages]
]
--test-- "2xx returns decoded body" [
	status: 200  body: {{"ok":true}}
	r: rest/get/pages
	is? r/ok true
]

--test-- "empty error body raises error with status" [
	status: 500  body: ""
	e: try [rest/get/emojis]
	all [error? e  did find form e "500"  not find form e "Invalid JSON"]
]
--test-- "non-JSON error body is shown" [
	status: 502  body: "<html>Bad gateway</html>"
	e: try [rest/get/emojis]
	all [error? e  did find form e "Bad gateway"]
]
--test-- "invalid JSON in successful response raises" [
	status: 200  body: "{"
	e: try [rest/get/emojis]
	all [error? e  did find form e "Invalid JSON"]
]


group "get/issues"

rest/*send: func[url request /local n][
	append/only requests reduce [url request]
	n: length? requests
	reduce [
		200
		compose #[
			Content-Type: "application/json"
			link: (either n < 3 [ajoin [{<https://api.github.com/p} 1 + n {>; rel="next"}]][""])
		]
		to-json array/initial 2 n
	]
]

--test-- "all pages" [
	clear requests
	is? rest/get/issues [1 1 2 2 3 3]
]
--test-- "/part trims across pages" [
	clear requests
	r: rest/get/issues/part 3
	is? reduce [r length? requests] [[1 1 2] 2]
]
--test-- "per_page in URL" [
	clear requests
	rest/get/issues/part 3
	did find form requests/1/1 "?per_page=3"
]


group "get/page-views"

rest/*do: :mock-do

--test-- "per day by default" [
	r: rest/get/page-views
	is? r/2 %repos/Oldes/Rebol3/traffic/views?per=day
]
--test-- "/week" [
	r: rest/get/page-views/week
	is? r/2 %repos/Oldes/Rebol3/traffic/views?per=week
]


group "GraphQL"

graphql/retry-delay: 0

user's: :mock-user's

calls: 0
replies: copy []
last-request: none
graphql/*send: func[url request /local r][
	calls: calls + 1
	last-request: request
	r: take replies
	if error? r [do r]
	r
]
reply: func[status json][reduce [status #[] to binary! json]]
setup: func[list][calls: 0  append clear replies reduce list]

--test-- "returns decoded data" [
	setup [reply 200 {{"data":{"a":1}}}]
	r: graphql/request "q" none
	is? r/data/a 1
]
--test-- "errors without data raise error" [
	setup [reply 200 {{"data":null,"errors":[{"message":"Bad query"}]}}]
	e: try [graphql/request "q" none]
	all [error? e  did find form e "Bad query"]
]
--test-- "4xx is not retried" [
	setup [reply 401 {{"message":"Bad credentials"}}  reply 200 {{"data":{}}}]
	e: try [graphql/request "q" none]
	all [error? e  calls == 1]
]
--test-- "5xx is retried" [
	setup [reply 502 "" reply 200 {{"data":{"a":1}}}]
	r: graphql/request "q" none
	is? reduce [calls r/data/a] [2 1]
]
--test-- "network error is retried" [
	setup [make error! "net down"  reply 200 {{"data":{"a":1}}}]
	r: graphql/request "q" none
	is? calls 2
]
--test-- "gives up after max-attempts" [
	setup [reply 502 "" reply 502 "" reply 502 "" reply 502 ""]
	e: try [graphql/request "q" none]
	all [error? e  calls == 3]
]
--test-- "unknown query name returns none" [
	setup []
	is? graphql/request 'no-such-query none #(none)
]
--test-- "sends POST with header map and auth" [
	setup [reply 200 {{"data":{}}}]
	graphql/request "q" none
	all [
		last-request/1 == 'POST
		map? last-request/2
		last-request/2/Authorization == "token T"
	]
]

user's: :real-user's



group "queries"

query-src: load %queries.reb
q: make object! query-src
balanced?: func[s [string!] /local n][
	n: 0
	foreach c s [switch c [#"{" [n: n + 1] #"}" [n: n - 1]]]
	n == 0
]

--test-- "repo-labels defined once" [
	n: 0
	parse query-src [any [quote repo-labels: (n: n + 1) | skip]]
	is? n 1
]
--test-- "all queries have balanced braces" [
	bad: copy []
	foreach w words-of q [unless balanced? q/:w [append bad w]]
	any [empty? bad  bad]
]
--test-- "commit queries have no redundant fragments" [
	not any [
		find q/last-10-commits  "on Repository"
		find q/next-100-commits "on Repository"
	]
]
--test-- "paging queries use $after cursor" [
	all [
		did find q/next-100-issues  "$after:String!"
		did find q/next-100-commits "$after:String!"
		not find q/next-100-issues  "after_issue"
	]
]


group "get/last-successful-run"

rest/*do: :real-do
body: none
rest/*send: func[url request][
	append/only requests reduce [url request]
	reduce [200 #[Content-Type: "application/json"] copy body]
]

--test-- "returns the newest successful run" [
	body: {{"total_count":2,"workflow_runs":[{"id":42,"head_sha":"abc"},{"id":41}]}}
	r: rest/get/last-successful-run "main.yml"
	is? reduce [r/id r/head_sha] [42 "abc"]
]
--test-- "request path with /branch" [
	clear requests
	body: {{"total_count":0,"workflow_runs":[]}}
	rest/get/last-successful-run/branch "main.yml" "main"
	is? form requests/1/1
	    "https://api.github.com/repos/Oldes/Rebol3/actions/workflows/main.yml/runs?status=success&per_page=1&branch=main"
]
--test-- "no successful run returns none" [
	body: {{"total_count":0,"workflow_runs":[]}}
	is? rest/get/last-successful-run "main.yml" none
]

group "get/run-artifacts"

rest/*do: :real-do
rest/*send: func[url request][
	append/only requests reduce [url request]
	reduce [
		200
		#[Content-Type: "application/json"]
		copy {{"total_count":2,"artifacts":[{"id":1,"name":"linux"},{"id":2,"name":"windows"}]}}
	]
]

--test-- "returns artifacts of the run" [
	clear requests
	r: rest/get/run-artifacts 42
	is? collect [foreach a r [keep a/name]] ["linux" "windows"]
]
--test-- "request path" [
	clear requests
	rest/get/run-artifacts 42
	is? form requests/1/1
	    "https://api.github.com/repos/Oldes/Rebol3/actions/runs/42/artifacts?per_page=100"
]
--test-- "/part limits the result" [
	r: rest/get/run-artifacts/part 42 1
	is? length? r 1
]


group "get/artifact"

status: 200
body: none
rest/*send: func[url request][
	append/only requests reduce [url request]
	reduce [status #[Content-Type: "application/zip"] copy body]
]

--test-- "returns zip as binary" [
	status: 200  body: #{504B0304 00}
	is? rest/get/artifact 7 #{504B0304 00}
]
--test-- "request URL and auth" [
	clear requests
	status: 200  body: #{504B0304}
	rest/get/artifact 7
	all [
		requests/1/1 == https://api.github.com/repos/Oldes/Rebol3/actions/artifacts/7/zip
		requests/1/2/1 == 'GET
		requests/1/2/2/Authorization == "token TEST"
	]
]
--test-- "expired artifact raises error" [
	status: 410  body: {{"message":"Artifact has expired"}}
	e: try [rest/get/artifact 7]
	all [error? e  did find form e "expired"]
]

group "post/release-asset"

status: 201
rest/*send: func[url request][
	append/only requests reduce [url request]
	reduce [status #[Content-Type: "application/json"] copy body]
]

--test-- "uploads data with octet-stream type" [
	clear requests
	status: 201  body: {{"id":5,"name":"r3.zip"}}
	r: rest/post/release-asset 9 "r3.zip" #{0102}
	all [
		r/id == 5
		requests/1/1 == https://uploads.github.com/repos/Oldes/Rebol3/releases/9/assets?name=r3.zip
		requests/1/2/1 == 'POST
		requests/1/2/2/Content-Type == "application/octet-stream"
		requests/1/2/2/Authorization == "token TEST"
		requests/1/2/3 == #{0102}
	]
]
--test-- "/type sets Content-Type" [
	clear requests
	status: 201  body: {{"id":6}}
	rest/post/release-asset/type 9 "notes.txt" #{41} "text/plain"
	is? requests/1/2/2/Content-Type "text/plain"
]
--test-- "name is escaped" [
	clear requests
	status: 201  body: {{"id":7}}
	rest/post/release-asset 9 "r3 linux.zip" #{00}
	did find form requests/1/1 "name=r3%20linux.zip"
]
--test-- "duplicate name raises error" [
	status: 422  body: {{"message":"Validation Failed"}}
	e: try [rest/post/release-asset 9 "r3.zip" #{00}]
	all [error? e  did find form e "Validation Failed"]
]

summary