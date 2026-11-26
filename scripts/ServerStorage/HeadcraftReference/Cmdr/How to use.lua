--[[

	╔═══════════════════════════════════════════════════════════════╗
	║                  CMDR ADMIN SYSTEM — HOW TO USE                  ║
	╚═══════════════════════════════════════════════════════════════╝

	This folder is a ready-to-use Cmdr admin command package.
	Copy it into another game and follow the steps below.

	──────────────────────────────────────────────────────────────────
	  STEP 1 — INSTALLATION
	──────────────────────────────────────────────────────────────────

	This folder mirrors the Roblox DataModel. Move each item from this
	folder into the matching service in your game:

	  1.  Move  ServerStorage > RoleConfig
	      into  game.ServerStorage

	  2.  Move  ServerScriptService > CmdrServer
	      into  game.ServerScriptService

	  3.  Move  ReplicatedStorage > Cmdr  (the whole folder + ModuleScript)
	      into  game.ReplicatedStorage

	  4.  Move  StarterPlayerScripts > CmdrClient
	      into  game.StarterPlayer > StarterPlayerScripts

	  5.  Delete this "How to use" script — it is just documentation.

	  6.  Delete the empty Cmdr folder from Workspace when done.

	──────────────────────────────────────────────────────────────────
	  STEP 2 — CONFIGURE ROLES
	──────────────────────────────────────────────────────────────────

	Open  ServerStorage.RoleConfig  (a ModuleScript).

	You will see three lists. Add Roblox UserIds (numbers) to each:

		Owners = {
			1,           -- Roblox (default example)
			9856230796,  -- WOKKY_Alex
		},

		Admins = {
			-- 123456789,
		},

		AllowedUsers = {
			-- 987654321,
		},

	  • Owners   — full command access, console shows  username@Owner$
	  • Admins   — same power as Owner, console shows   username@Admin$
	  • Allowed  — same power, console shows              username@Allowed$

	All three roles have the SAME command power.
	The only difference is the title shown in the console prompt.

	HOW TO FIND A USER'S ID:
	  Go to their Roblox profile page. The URL looks like:
	  roblox.com/users/123456789/profile
	  The number 123456789 is their UserId.

	──────────────────────────────────────────────────────────────────
	  STEP 3 — GAME CREATOR AUTO-OWNER
	──────────────────────────────────────────────────────────────────

	The CmdrServer script automatically detects the game creator.

	  • If the game is owned by a USER:
	    Their UserId is pulled from game.CreatorId and they are
	    automatically given the Owner role. You do NOT need to add
	    yourself to the Owners list.

	  • If the game is owned by a GROUP:
	    game.CreatorId returns the group Id, not a player UserId.
	    You must manually add the group owner's UserId to the
	    Owners list in RoleConfig.

	──────────────────────────────────────────────────────────────────
	  STEP 4 — USING THE CONSOLE IN-GAME
	──────────────────────────────────────────────────────────────────

	  • Press F2 to open/close the command console.

	  • If you are whitelisted, the console opens and shows your role
	    in the prompt, for example:

	      WOKKY_Alex@Owner$

	  • If you are NOT whitelisted, pressing F2 does nothing.
	    The console is completely disabled for non-whitelisted users.

	  • Type a command and press Enter to run it.
	  • Type  help  to see all available commands.

	──────────────────────────────────────────────────────────────────
	  STEP 5 — AVAILABLE COMMANDS
	──────────────────────────────────────────────────────────────────

	Cmdr includes built-in commands in three categories:

	  ADMIN COMMANDS:
	    announce    — send a message to all players
	    kick        — kick a player from the server
	    kill        — kill a player's character
	    respawn     — respawn a player's character
	    teleport    — teleport one player to another
	    gotoPlace   — take all players to a different place

	  DEBUG COMMANDS:
	    blink       — teleport forward through walls
	    fetch       — pull a player to your position
	    position    — print your current position
	    thru        — walk through walls
	    uptime      — show server uptime
	    version     — show Cmdr version

	  UTILITY COMMANDS:
	    alias       — create command shortcuts
	    bind        — bind a command to a key
	    clear       — clear the console
	    echo        — print text to the console
	    edit        — edit a variable
	    help        — list all commands
	    history     — show command history
	    math        — evaluate a math expression
	    var         — manage variables

	  Type  help <command>  in the console for details on any command.

	──────────────────────────────────────────────────────────────────
	  SECURITY
	──────────────────────────────────────────────────────────────────

	This system has TWO layers of protection:

	  Layer 1 (Client): Non-whitelisted players cannot open the
	    console at all — F2 does nothing for them.

	  Layer 2 (Server): The BeforeRun hook on the server blocks
	    any command from a non-whitelisted player, even if they
	    somehow bypass the client-side lock.

	──────────────────────────────────────────────────────────────────
	  TROUBLESHOOTING
	──────────────────────────────────────────────────────────────────

	  Problem: Console won't open when I press F2.
	    → Make sure your UserId is in RoleConfig (or you are the
	      game creator). Check the server output for the line:
	      "[Cmdr Role Manager] Loaded with..."

	  Problem: Console opens but says "You are not authorized."
	    → This should not happen if your UserId is listed.
	      Double-check the UserId number is correct.

	  Problem: Group-owned game, creator is not auto-owner.
	    → This is expected. Add the group owner's UserId to the
	      Owners list in RoleConfig manually.

	──────────────────────────────────────────────────────────────────
	  FILE OVERVIEW
	──────────────────────────────────────────────────────────────────

	  ServerStorage.RoleConfig      → Edit this to add UserIds
	  ServerScriptService.CmdrServer → Server logic (roles + security)
	  ReplicatedStorage.Cmdr        → The Cmdr engine (don't edit)
	  StarterPlayerScripts.CmdrClient → Client console (F2 key)

]]

print("[Cmdr] This 'How to use' script is documentation only. Read it, then delete it after setup.")
