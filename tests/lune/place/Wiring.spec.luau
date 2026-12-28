--[[
	The wiring a real player depends on, which the engine walkthrough
	(tests/engine/walkthrough.luau) cannot see: it starts StoryHost itself,
	replaces send and calls the handlers directly. Without these checks the
	game could lose a connection or stop starting while every tier stays
	green. The adapters need the engine, so their source is read as text and
	compared with whitespace collapsed.
]]

local Lex = require("../../../tools/lib/lex")
local Net = require("../../../src/core/Net")
local bootstrap = require("../bootstrap")
local fs = require("@lune/fs")

local function collapsed(text: string): string
	return (string.gsub(text, "%s+", " "))
end

local sources: { [string]: string } = {}

-- A file's code, comments removed, whitespace collapsed.
local function source(path: string): string
	if not sources[path] then
		local code = string.gsub(bootstrap.readSource(path), "%-%-%[%[.-%]%]", "")
		sources[path] = collapsed((string.gsub(code, "%-%-[^\n]*", "")))
	end
	return sources[path]
end

local SERVER = "src/server"

-- Each piece of wiring, exactly as written, by the file it is in.
local WIRING: { { file: string, label: string, code: string } } = {
	{
		file = "StoryHost.luau",
		label = "send delivers over the remote by default",
		code = "local send = function(player: any, remote: RemoteEvent, ...: any)\n\tremote:FireClient(player, ...)\nend",
	},
	{
		file = "StoryHost.luau",
		label = "a joining player gets a session",
		code = "Players.PlayerAdded:Connect(initPlayer)",
	},
	{
		file = "StoryHost.luau",
		label = "a joining player's Character is dressed as Amy",
		code = "Players.PlayerAdded:Connect(CharacterHost.dressPlayer)",
	},
	{
		file = "StoryHost.luau",
		label = "a leaving player's session ends",
		code = "Players.PlayerRemoving:Connect(StoryHost.onPlayerRemoving)",
	},
	{
		file = "StoryHost.luau",
		label = "a leaving player's Save gets their last Progress and is released",
		code = "Persist.release(player, StoryHost.progress(player))",
	},
	{
		file = "StoryHost.luau",
		label = "a joining player's Save is opened",
		code = "newSession(player, nil)\n\t\tPersist.open(player)",
	},
	{
		file = "StoryHost.luau",
		label = "Progress is recorded after every step that raised Story events",
		code = "if #events > 0 then\n\t\tPersist.record(session.player, session.engine:snapshot())",
	},
	{
		file = "StoryHost.luau",
		label = "the host waits for DialogueFinished with no time limit: no timed reading",
		code = "while session.alive and not session.dialogueDone do\n\t\ttask.wait(0.1)\n\tend",
	},
	{
		file = "StoryHost.luau",
		label = "every Story event a step raises is logged to analytics",
		code = "local function recordAfter(session: Session, events: { Events.StoryEvent })\n\tAnalytics.storyEvents(session.player, events)",
	},
	{
		file = "StoryHost.luau",
		label = "a player's visit is logged: joining, and leaving with its length",
		code = "Persist.open(player)\n\t\tAnalytics.joined(player)",
	},
	{
		file = "StoryHost.luau",
		label = "a leaving player's SessionEnded is logged",
		code = "Analytics.left(player)",
	},
	{
		file = "StoryHost.luau",
		label = "the Story waits while the Title screen is offered: no Player event is handled",
		code = "if not session or session.busy or session.offered then\n\t\treturn",
	},
	{
		file = "StoryHost.luau",
		label = "/title ends the session where it is and offers the Title screen at its Progress",
		code = "newSession(player, progress)\n\tPersist.record(player, progress)\n\tshowTitle(sessions[player], save, offer)",
	},
	{
		file = "StoryHost.luau",
		label = "offering the Title screen holds the Story and sends ShowTitle",
		code = 'session.offered = save\n\tmessage(session.player, "ShowTitle", table.pack(offer.chapter, offer.canContinue))',
	},
	{
		file = "Dev/DevShortcuts.luau",
		label = "the Dev shortcut /title reaches StoryHost.offerTitle",
		code = 'elseif shortcut.kind == "title" then\n\t\treturn StoryHost.offerTitle(player)',
	},
	{
		file = "FaultLog.luau",
		label = "every Fault is logged to analytics",
		code = "warn(Fault.line(name, playerId, why))\n\tAnalytics.fault(name, player)",
	},
	{
		file = "StoryHost.luau",
		label = "Roblox's text chat shows only where Config.chat says (Dev, not Release)",
		code = "(chat :: any).Enabled = Config.chat",
	},
	{
		file = "StoryHost.luau",
		label = "the chat is set when the Story starts",
		code = 'assert(not remotes, "StoryHost has already started")\n\tapplyChat()',
	},
	{
		file = "Persist.luau",
		label = "BindToClose releases every Save",
		code = "pcall(game.BindToClose, game, function()\n\t\tPersist.close(progressOf)\n\tend)",
	},
	{
		file = "StoryHost.luau",
		label = "talk prompts and Zones are connected to the host",
		code = "PromptBridge.connect(CharacterHost.prompts(), zones, StoryHost.handle, playersToPoll)",
	},
	{
		file = "StoryHost.luau",
		label = "a Pickup touch reaches the host as TouchedPickup",
		code = 'StoryHost.handle(player, { kind = "TouchedPickup", pickup = pickup })',
	},
	{
		file = "PromptBridge.luau",
		label = "every talk prompt reaches its handler",
		code = "prompt.Triggered:Connect(function(player)\n\tPromptBridge.onTalkPromptTriggered(character, player)\nend)",
	},
	{
		file = "PromptBridge.luau",
		label = "a Zone touch is EnteredZone",
		code = 'part.Touched:Connect(function(hit)\n\tlocal player = hit.Parent and Players:GetPlayerFromCharacter(hit.Parent :: Model)\n\tif player then\n\thandle(player, { kind = "EnteredZone", zone = zone })',
	},
	{
		file = "PromptBridge.luau",
		label = "the Zone poll raises EnteredZone for a Zone the player is inside",
		code = 'if inside(part, root) then\n\tlocal event: Events.PlayerEvent = { kind = "EnteredZone", zone = zone }\n\ttask.spawn(handle, player, event)',
	},
	{
		file = "PickupHost.luau",
		label = "a Pickup touch is handled",
		code = "part.Touched:Connect(function(hit)",
	},
}

-- The adapter files of src/server (its Dev folder is checked on its own).
local serverFiles = {}
for _, file in fs.readDir(`{bootstrap.REPO_ROOT}/{SERVER}`) do
	if string.match(file, "%.luau$") then
		table.insert(serverFiles, file)
	end
end
table.sort(serverFiles)

-- Every Script in src/server, and the one thing it does.
local SCRIPTS: { [string]: string } = {
	["StoryServer.server.luau"] = "require(script.Parent.StoryHost).start()",
	["SceneServer.server.luau"] = "require(script.Parent.SceneBuilder).build()",
}

local CLIENT = "src/client/StoryClient.client.luau"

return function(t: any)
	local describe, it, expect = t.describe, t.it, t.expect

	describe("server wiring", function()
		for _, file in serverFiles do
			if string.match(file, "%.server%.luau$") then
				it(`{file} is thin: it only {SCRIPTS[file] or "(not listed)"}`, function()
					expect(source(`{SERVER}/{file}`)).toBe(` {SCRIPTS[file]} `)
				end)
			end
		end

		it("Dev/DevServer.server.luau is thin: it only starts the Dev shortcuts", function()
			expect(source(`{SERVER}/Dev/DevServer.server.luau`)).toBe(" require(script.Parent.DevShortcuts).start() ")
		end)

		it("calls FireClient in one place only, inside send", function()
			local count = 0
			for _, file in serverFiles do
				local _, found = string.gsub(source(`{SERVER}/{file}`), ":FireClient%(", "")
				count += found
			end
			expect(count).toBe(1)
		end)

		for _, wire in WIRING do
			it(wire.label, function()
				expect(source(`{SERVER}/{wire.file}`)).toContain(collapsed(wire.code))
			end)
		end

		it("leaves Space to the jump: the client never advances on it", function()
			expect(source(CLIENT)).never.toContain("KeyCode.Space")
		end)

		it("has the Talk-and-advance button press as TalkAndAdvance says, on every class", function()
			expect(source(CLIENT)).toContain(
				"talkButton.Activated:Connect(function() if PauseScreen.paused(pause) then return end local action = TalkAndAdvance.press(dialogue.lines ~= nil, promptDistances())"
			)
			expect(source(CLIENT)).toContain("talkButton.Visible = TalkAndAdvance.shown(open, prompts)")
		end)

		for name, remote in Net.REMOTES do
			if remote.direction == "toServer" then
				it(`hands {name} from the client, payload checked, to StoryHost.on{name}`, function()
					expect(source(`{SERVER}/StoryHost.luau`)).toContain(
						`made.{name}.OnServerEvent:Connect(fromClient("{name}", StoryHost.on{name}))`
					)
				end)
				it(`has the client send {name}`, function()
					local call = if #remote.args == 0 then `{name}:FireServer()` else `{name}:FireServer(`
					expect(source(CLIENT)).toContain(call)
				end)
			else
				it(`has the client render {name}, payload checked`, function()
					expect(source(CLIENT)).toContain(`{name}.OnClientEvent:Connect(Net.guard("{name}", `)
				end)
			end
		end
	end)

	-- No timed reading, in the binder: the only way a Dialogue moves on is
	-- advance(), and it is reached only from the player's input. Each
	-- input below holds one call; a call anywhere else (a task.delay, a
	-- timer) makes the count differ.
	describe("client wiring", function()
		local INPUTS: { { input: string, code: string } } = {
			{ input = "a click anywhere on a PC", code = "clickCatcher.Activated:Connect(advance)" },
			{ input = "a tap or click on the dialogue box", code = "dialogueFrame.Activated:Connect(advance)" },
			{ input = "a tap or click on the Chapter card", code = "titleOverlay.Activated:Connect(advance)" },
			{
				input = "E or Enter",
				code = "or input.KeyCode == Enum.KeyCode.Return then advance() end end)",
			},
			{
				input = "the Talk-and-advance button (Next on every class, a PC included)",
				code = 'if action == "advance" then advance()',
			},
		}

		for _, each in INPUTS do
			it(`advances a Dialogue on {each.input}`, function()
				expect(source(CLIENT)).toContain(each.code)
			end)
		end

		it("reaches advance() only from those inputs: no timed reading", function()
			local uses = 0
			-- the raw file, not source(): the lexer needs it uncollapsed
			local tokens = Lex.tokens(bootstrap.readSource(CLIENT))
			for i, token in tokens do
				local before = tokens[i - 1]
				local member = before and before.kind == "symbol" and (before.value == "." or before.value == ":")
				local defined = before and before.value == "function"
				if token.kind == "name" and token.value == "advance" and not member and not defined then
					uses += 1
				end
			end
			expect(uses).toBe(#INPUTS)
		end)
	end)
end
