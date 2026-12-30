--!strict
-- Messages.luau: player-facing text for refused actions and for why Deploy is unavailable.

local Messages = {}

Messages.REASONS = {
	BagFull = "Bag full",
	LoanerItem = "Loaned gear can't be insured",
	NothingToInsure = "Nothing to insure",
	TooFar = "Get closer",
	Obstructed = "Something is in the way",
	NotOnYacht = "Return to the yacht first",
	TakenByOther = "Someone got there first",
	AlreadyLooted = "Already opened",
	NotReady = "That extraction isn't open",
	ExtractClosed = "That extraction has left",
	BadExtract = "That extraction isn't running this raid",
	AlreadyCalled = "Already called. It's on its way",
	TooLateToCall = "Too late to call. Find another way out",
	RaidInProgress = "Raid in progress",
	DeployFailed = "Couldn't deploy. Try again",
	ProfileNotReady = "Loading your saved items",
	NotSaved = "Couldn't insure. Try again",
	InsurancePending = "Still insuring",
	TooSoon = "Wait a moment",
	RaidClosed = "This raid is closed to new players",
	RaidFull = "This raid is full",
	AlreadyPlayed = "You already played this raid",
	TooLate = "Too late to board",
	NoSafeSpawn = "Nowhere safe to land right now. Nothing was lost. Try again",
	BadContainer = "Nothing to open there",
	OldRaid = "That raid is over",
} :: { [string]: string }

-- There is no other server to send anyone to yet, so the lobby says to wait.
Messages.DEPLOY_BLOCKS = {
	RaidClosed = "A raid is under way and closed to new players. The next one opens when it ends.",
	RaidFull = "This raid is full. You can deploy if a place opens up or when the next raid starts.",
	AlreadyPlayed = "You've finished this raid. The next one opens when everyone is out.",
} :: { [string]: string }

return Messages
