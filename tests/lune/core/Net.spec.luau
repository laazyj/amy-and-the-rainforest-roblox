--[[
	The Net contract: the remotes and their payloads, the World commands that
	reach the client, and the rejection of malformed payloads.
]]

local Net = require("../../../src/core/Net")
local Settings = require("../../../src/core/Settings")

return function(t: any)
	local describe, it, expect = t.describe, t.it, t.expect

	describe("Net.check", function()
		it("accepts each remote's payload", function()
			expect(Net.check("ShowDialogue", table.pack({ { speaker = "Narrator", text = "She rushed Home..." } }))).toBe(
				true
			)
			expect(Net.check("SetObjective", table.pack("Tell Mum"))).toBe(true)
			expect(Net.check("SetObjective", table.pack(nil))).toBe(true)
			expect(Net.check("ShowChapter", table.pack("Chapter One", "One Beautyfull Sunday"))).toBe(true)
			expect(Net.check("ShowEnding", table.pack("The end ♥", "a story by Clara"))).toBe(true)
			expect(Net.check("DialogueFinished", { n = 0 })).toBe(true)
			expect(Net.check("ClientReady", { n = 0 })).toBe(true)
			expect(Net.check("ShowTitle", table.pack("Chapter Two — The Unexplored World", true))).toBe(true)
			expect(Net.check("TitleChoice", table.pack("continue"))).toBe(true)
			local settings = Settings.change(Settings.DEFAULTS, "textScale", 1)
			expect(Net.check("ApplySettings", table.pack(settings))).toBe(true)
			expect(Net.check("ChangeSettings", table.pack(Settings.DEFAULTS))).toBe(true)
			expect(Net.check("SetPaused", table.pack(true))).toBe(true)
		end)

		local malformed: { { any } } = {
			{ "Shout", { n = 0 }, "unknown remote Shout" },
			{ "ShowDialogue", table.pack({}), "argument 1 must be lines" },
			{ "ShowDialogue", table.pack("WOOF!"), "argument 1 must be lines" },
			{ "ShowDialogue", table.pack({ { speaker = "Sam the Dog", text = 1 } }), "argument 1 must be lines" },
			{ "SetObjective", table.pack(42), "argument 1 must be string?" },
			{ "ShowChapter", table.pack("Chapter One"), "argument 2 must be string" },
			{ "ShowEnding", table.pack("a", "b", "c"), "takes 2 argument(s), got 3" },
			{ "DialogueFinished", table.pack("done"), "takes 0 argument(s), got 1" },
			{ "ClientReady", table.pack(true), "takes 0 argument(s), got 1" },
			{ "ShowTitle", table.pack("Chapter Two", "yes"), "argument 2 must be boolean" },
			{ "TitleChoice", table.pack(7), "argument 1 must be string" },
			{ "FrameShot", table.pack(nil, "Fox"), "argument 1 must be string" },
			{ "FrameShot", table.pack("MeetCharacter", 7), "argument 2 must be string?" },
			{ "ApplySettings", table.pack(nil), "argument 1 must be settings" },
			{ "ApplySettings", table.pack({ volume = 1 }), "argument 1 must be settings" },
			{ "ChangeSettings", table.pack(Settings.change(Settings.DEFAULTS, "volume", -1), true), "takes 1" },
			{
				"ChangeSettings",
				table.pack({ volume = 11, textScale = 1, highContrast = false, font = "standard" }),
				"argument 1 must be settings",
			},
			{
				"ChangeSettings",
				table.pack({ volume = 1, textScale = 1, highContrast = false, font = "standard", admin = true }),
				"argument 1 must be settings",
			},
			{ "SetPaused", table.pack("yes"), "argument 1 must be boolean" },
			{ "SetPaused", { n = 0 }, "argument 1 must be boolean" },
		}
		for _, case in malformed do
			it(`rejects a malformed {case[1]} payload: {case[3]}`, function()
				local ok, reason = Net.check(case[1], case[2])
				expect(ok).toBe(false)
				expect(reason).toContain(case[3])
			end)
		end
	end)

	describe("Net.guard", function()
		it("passes a payload that holds to the handler, nil arguments included", function()
			local received: any
			local guarded = Net.guard("SetObjective", function(...)
				received = table.pack(...)
			end, function(reason)
				error(reason)
			end)
			guarded(nil)
			expect(received).toEqual({ n = 1 })
			guarded("Tell Mum")
			expect(received).toEqual(table.pack("Tell Mum"))
		end)

		it("drops a malformed payload and says why", function()
			local handled, reason = false, nil
			local guarded = Net.guard("ShowChapter", function()
				handled = true
			end, function(why)
				reason = why
			end)
			guarded("Chapter One")
			expect(handled).toBe(false)
			expect(reason).toBe("dropped a malformed ShowChapter: ShowChapter argument 2 must be string, got nil")
		end)
	end)

	describe("Net.message", function()
		it("carries ShowDialogue, SetObjective and both cards to the client", function()
			local lines = { { speaker = "Amy", text = "Deal." } }
			local remote, args = Net.message({ kind = "ShowDialogue", lines = lines })
			expect(remote).toBe("ShowDialogue")
			expect(args).toEqual(table.pack(lines))
			remote, args = Net.message({ kind = "SetObjective", text = nil })
			expect(remote).toBe("SetObjective")
			expect(args and args.n).toBe(1)
			remote = Net.message({ kind = "ShowChapterCard", title = "a", subtitle = "b", ending = false })
			expect(remote).toBe("ShowChapter")
			remote, args =
				Net.message({ kind = "ShowChapterCard", title = "The end ♥", subtitle = "b", ending = true })
			expect(remote).toBe("ShowEnding")
			expect(args).toEqual(table.pack("The end ♥", "b"))
		end)

		it("carries FrameShot to the client with its Character, or nil for none", function()
			local remote, args = Net.message({ kind = "FrameShot", shot = "MeetCharacter", character = "Lion" })
			expect(remote).toBe("FrameShot")
			expect(args).toEqual(table.pack("MeetCharacter", "Lion"))
			remote, args = Net.message({ kind = "FrameShot", shot = "ForestWallReveal" })
			expect(remote).toBe("FrameShot")
			expect(args).toEqual(table.pack("ForestWallReveal", nil))
		end)

		it("carries PlayCue to the client by the Cue's name", function()
			local remote, args = Net.message({ kind = "PlayCue", cue = "cue:sam_bark" })
			expect(remote).toBe("PlayCue")
			expect(args).toEqual(table.pack("cue:sam_bark"))
			expect(Net.check("PlayCue", table.pack(7))).toBe(false)
		end)

		it("keeps the other World commands on the server", function()
			expect(Net.message({ kind = "MoveCharacter", character = "Sam", spot = "Farm" })).toBeNil()
			expect(Net.message({ kind = "Wait", seconds = 3.2 })).toBeNil()
		end)

		it("only names remotes in the contract, sent to the client", function()
			for _, command in
				{
					{ kind = "ShowDialogue", lines = { { speaker = "Amy", text = "Hi" } } },
					{ kind = "SetObjective", text = "x" },
					{ kind = "ShowChapterCard", title = "a", subtitle = "b", ending = false },
					{ kind = "ShowChapterCard", title = "a", subtitle = "b", ending = true },
					{ kind = "FrameShot", shot = "Dialogue", character = "Dad" },
					{ kind = "FrameShot", shot = "MachineFinale" },
					{ kind = "PlayCue", cue = "cue:machine_stop" },
				} :: { any }
			do
				local remote, args = Net.message(command)
				assert(remote and args, command.kind)
				expect(Net.REMOTES[remote].direction).toBe("toClient")
				expect(Net.check(remote, args)).toBe(true)
			end
		end)
	end)
end
