Rebol [
	title: "GitHub REST API"
]

rest: context [
	api.github: https://api.github.com/
	owner:
	repository: none

	data: make map! 4
	response: none

	max-attempts: 10       ;; max requests while the server answers 202 (Accepted)
	net-attempts: 3        ;; max tries of an idempotent request on network errors and 502/503/504
	upload-timeout: 120    ;; seconds to wait for GitHub's answer to an asset upload (default HTTP timeout is 15)
	retry-delay:  0:0:2    ;; wait between them

	use-repo: func[
		"Sets the repository used by REST calls"
		o [any-word! any-string!] "Owner"
		r [any-word! any-string!] "Repository name"
	][ owner: o repository: r ]

	get: object [
		artifact: func[
			"Downloads an artifact as a zip archive (binary)"
			id [integer!] "Artifact ID (e.g. `id` from `get/run-artifacts`)"
			/local path
		][
			path: ajoin [%repos/ owner %/ repository %/actions/artifacts/ id %/zip]
			response: *send api.github/:path reduce ['GET *header]
			if response/1 >= 400 [*response-body] ;; raises with GitHub's message (e.g. 410 for expired)
			response/3
		]
		issue: func[
			"Gets an issue by its number"
			number [integer!]
		][
			*do 'GET [%repos/ owner %/ repository %/issues/ number] none
		]
		issues: func[
			"Lists issues (and pull requests) in a repository."
			/part limit [integer!] "Limits number of received issues to a given length"
		][
			*get-pages ajoin [%repos/ owner %/ repository %/issues] none limit
		]
		issue-comments: func[
			{Gets all comments of an issue by its number}
			number [integer!]
		][
			*do 'GET [%repos/ owner %/ repository %/issues/ number %/comments] none
		]
		issue-labels: func[
			{Gets all labels of an issue by its number}
			number [integer!]
		][
			*do 'GET [%repos/ owner %/ repository %/issues/ number %/labels] none
		]

		current-user: func[
			"Gets the authenticated user"
		][
			*do 'GET %user none
		]

		workflows: func[
			"Lists the workflows in a repository."
		][
			*do 'GET [%repos/ owner %/ repository %/actions/workflows] none
		]

		artifacts: func[
			"Lists all artifacts for a repository."
			/part limit [integer!] "Limits number of received artifacts to a given length"
		][
			*get-pages ajoin [%repos/ owner %/ repository %/actions/artifacts] 'artifacts limit
		]

		page-views: func[
			"Get the total number of views and breakdown per day or week for the last 14 days."
			/week "Breakdown per week (default: per day)"
		][
			*do 'GET [
				%repos/ owner %/ repository
				%/traffic/views?per= either/only week %week %day
			] none
		]
		popular-paths: func[
			"Get the top 10 popular contents over the last 14 days."
		][
			*do 'GET [%repos/ owner %/ repository %/traffic/popular/paths] none
		]
		popular-referrers: func[
			"Get the top 10 referrers over the last 14 days."
		][
			*do 'GET [%repos/ owner %/ repository %/traffic/popular/referrers] none
		]
		contributors: func[
			"Returns the total number of commits authored by the contributor"
		][
			*do 'GET [%repos/ owner %/ repository %/stats/contributors] none
		]

		emojis: func[
			"Lists all the emojis available to use on GitHub."
		][
			*do 'GET %emojis none
		]

		pages: func[
			"Gets information about a GitHub Pages site."
		][
			*do 'GET [%repos/ owner %/ repository %/pages] none
		]
		last-successful-run: func[
			"Returns the last successful run of a workflow (none if there is none)"
			workflow [integer! any-string!] "Workflow ID or file name (e.g. main.yml)"
			/branch name [any-string!] "Only runs on this branch"
			/local res
		][
			res: *do 'GET [
				%repos/ owner %/ repository %/actions/workflows/ workflow
				%/runs?status=success&per_page=1
				if branch [ajoin ["&branch=" name]]
			] none
			all [map? res  block? res/workflow_runs  first res/workflow_runs]
		]
		run-artifacts: func[
			"Lists artifacts of a workflow run."
			run-id [integer!] "Workflow run ID (e.g. `id` from `get/last-successful-run`)"
			/part limit [integer!] "Limits number of received artifacts to a given length"
		][
			*get-pages ajoin [%repos/ owner %/ repository %/actions/runs/ run-id %/artifacts] 'artifacts limit
		]
		release-assets: func[
			"Lists assets of a release."
			release-id [integer!] "Release ID"
		][
			*get-pages ajoin [%repos/ owner %/ repository %/releases/ release-id %/assets] none none
		]
	]

	post: object [
		issue: func[
			"Creates an issue"
			data [map!] "title, body, labels etc.."
		][
			if any-string? data/labels [
				data: copy data ;; don't modify the caller's map
				data/labels: reduce [data/labels]
			]
			*do 'POST [%repos/ owner %/ repository %/issues] data
		]

		issue-comment: func[
			{Adds a comment to an issue by its number}
			number  [integer!]
			body    [string!]
		][
			clear data
			data/body: body
			*do 'POST [%repos/ owner %/ repository %/issues/ number %/comments] data
		]

		issue-label: func[
			{Adds a label(s) to an issue by its number}
			number  [integer!]
			label   [any-string! block!]
		][
			clear data
			append data/labels: clear [] label
			*do 'POST [%repos/ owner %/ repository %/issues/ number %/labels] data
		]

		label: func[
			{Creates a label}
			name  [string!]
			desc  [string!]
			color [string!]
		][
			clear data
			data/name: name
			data/description: desc
			data/color: color 
			*do 'POST [%repos/ owner %/ repository %/labels] data
		]

		release: func[
			"Creates a release"
			tag_name   [string!] "Required. The name of the tag."
			target     [string!] "Specifies the commitish value that determines where the Git tag is created from. Can be any branch or commit SHA. Unused if the Git tag already exists."
			name       [string!] "The name of the release."
			body       [string! none!] "Text describing the contents of the tag."
			draft      [logic!]  {true to create a draft (unpublished) release, false to create a published one.}
			prerelease [logic!] {true to identify the release as a prerelease. false to identify the release as a full release.}
		][
			clear data
			data/tag_name:         tag_name
			data/target_commitish: target
			data/name:             name
			if body [data/body:    body]
			data/draft:            draft
			data/prerelease:       prerelease
			*do 'POST [%repos/ owner %/ repository %/releases] data
		]

		release-asset: func[
			"Uploads a file as a release asset (retried on network errors and 502/503/504)"
			release-id [integer!] "Release ID (e.g. `id` returned by `post/release`)"
			name       [any-string!] "Asset file name"
			data       [binary!]
			/type mime [string!] "Content-Type; default: application/octet-stream"
			/local header url result asset tries delay
		][
			header: *header
			header/Content-Type: any [mime "application/octet-stream"]
			url: as url! ajoin [
				https://uploads.github.com/repos/ owner #"/" repository
				%/releases/ release-id "/assets?name=" enhex form name
			]
			tries: net-attempts
			delay: retry-delay
			forever [
				result: try [*send/timeout url reduce ['POST header data] upload-timeout]
				unless any [error? result  find [502 503 504] result/1][
					response: result
					return *response-body
				]
				;; The upload may have reached GitHub anyway: keep a complete asset, remove a partial one
				asset: none
				foreach a get/release-assets release-id [if a/name == form name [asset: a break]]
				if asset [
					if all [asset/state == "uploaded"  asset/size == length? data][return asset]
					delete/release-asset asset/id
				]
				if 0 >= tries: tries - 1 [
					if error? result [do result]
					response: result
					return *response-body ;; raises the 5xx error
				]
				log-info 'GitHub ["Retrying upload of" name "after:" either error? result [any [result/arg2 result/id]][result/1]]
				wait delay
				delay: delay * 2
			]
		]

		markdown: func[
			"Render a Markdown document"
			text  [string!] "The Markdown text to render in HTML."
			/context
			 repo [any-string! path!] "The repository context to use when creating references."
		][
			clear data
			data/text: text
			if context [
				data/mode: "gfm"
				data/context: form repo
			]
			*do 'POST %markdown data
		]
	]

	edit: object [
		issue: func[
			"Updates an issue by its number"
			number [integer!]
			data   [map!] "Fields to change (title, body, state, labels etc.)"
		][
			*do 'PATCH [%repos/ owner %/ repository %/issues/ number] data
		]
	]

	delete: object [
		release-asset: func[
			"Deletes a release asset"
			asset-id [integer!] "Asset ID"
		][
			*do 'DELETE [%repos/ owner %/ repository %/releases/assets/ asset-id] none
		]
	]

	run: object [
		workflow: func[
			"Triggers a workflow_dispatch event for a workflow."
			id [integer! string!] "Workflow ID or file name (e.g. main.yml)"
			/ref branch [any-string!] "Git reference (branch or tag); default: main"
			/with inputs [map!] "Input keys and values configured in the workflow file"
		][
			clear data
			data/ref: any [branch @main]
			data/inputs: any [inputs make map! 4]
			*do 'POST [%repos/ owner %/ repository %/actions/workflows/ id %/dispatches] data
		]
	]

	;- Internal functions...
	*send: func[
		"Sends an HTTP request and returns [status headers body]; retries idempotent requests on network errors and 502/503/504"
		url     [url!]
		request [block!] "[method headers data]"
		/timeout time [integer! time!] "Response timeout (default: the HTTP scheme's)"
		/local tries delay result
	][
		tries: either find [GET HEAD PUT DELETE] request/1 [net-attempts][1]
		delay: retry-delay
		forever [
			result: try [*write url request time]
			unless any [
				error? result
				find [502 503 504] result/1
			][	return result ]
			if 0 >= tries: tries - 1 [
				if error? result [do result]
				return result ;; the 5xx response is reported by *response-body
			]
			log-info 'GitHub [
				"Retrying" request/1 url "after:"
				either error? result [any [result/arg2 result/id]][result/1]
			]
			wait delay
			delay: delay * 2
		]
	]
	*write: func[
		"Performs a single HTTP request"
		url     [url!]
		request [block!]
		time    [integer! time! none!] "Response timeout (none for the default)"
		/local port
	][
		either time [
			port: make port! url
			port/spec/timeout: time
			write/all port request
		][	write/all url request ]
	]
	*do: func[
		"Sends a REST request and returns the decoded response body"
		method [word!] "HTTP method"
		path   [block! file!] "API path (block is joined)"
		data   [map! none!] "JSON payload"
		/local header tries
	][
		header: *header
		if map? data [
			header/Content-Type:  "application/json"
			data: to-json data
		]
		if block? path [path: ajoin path]
		;; When the server responds with 202 (Accepted), wait and retry (limited).
		tries: max-attempts
		while [
			response: *send api.github/:path reduce [method header data]
			all [response/1 == 202  0 < tries: tries - 1]
		][	wait retry-delay ]
		*response-body
	]
	*header: function[
		"Returns request headers with the GitHub token"
	][
		header: clear #[]
		header/Authorization: *token
		header/Accept: "application/vnd.github+json"
		header/X-GitHub-Api-Version: "2022-11-28"
		header
	]
	*next-page: func[
		"Follows the `next` link of the last response; returns its body or none"
		/local links link url rel
	][
		links: clear #[]
		if all [
			string? link: select response/2 'link
			parse link [
				any [
					thru #"<" copy url: to #">"
					thru {; rel="} copy rel: to {"} (
						rel: to word! rel
						links/:rel: as url! url
					)
				] to end
				;(?? links)
			]
			links/next
		][
			response: *send links/next reduce ['GET *header]
			*response-body
		]
	]
	*response-body: func[
		"Returns the body of the last response, JSON decoded; raises on HTTP errors"
		/local tmp type codes
	][
		;; Not all responses are in JSON format! (and error responses may have an empty body)
		if all [
			type: select response/2 'Content-Type
			find type "json"
			not empty? response/3
		][
			either error? tmp: try [load-json response/3][
				if response/1 < 400 [do tmp] ;; invalid JSON in a successful response
			][	response/3: tmp ]
		]
		if response/1 >= 400 [
			fail ajoin [
				"GitHub API error " response/1
				all [
					codes: select system/catalog 'http-status-codes
					tmp: select codes response/1
					ajoin [" " tmp]
				]
				any [
					all [map? response/3  response/3/message  ajoin [": " response/3/message]]
					all [string? response/3  not empty? trim copy response/3  ajoin [": " response/3]]
				]
			]
		]
		response/3
	]
	*get-pages: func[
		"GETs a paginated list, following `next` links"
		path  [any-string!]
		field [word! none!]    "Field holding the list, or none when the body is the list"
		limit [integer! none!] "Max number of items"
		/local result tmp
	][
		append path ajoin [
			either find path #"?" [#"&"][#"?"]
			"per_page=" min 100 max 1 any [limit 100]
		]
		result: make block! 100
		response: *send api.github/:path reduce ['GET *header]
		tmp: *response-body
		while [
			if field [tmp: all [map? tmp  tmp/:field]]
			block? tmp
		][
			append result tmp
			unless any [none? limit  limit > length? result][break]
			tmp: *next-page
		]
		if all [limit  limit < length? result][clear skip result limit]
		result
	]
]