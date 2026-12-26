require("zoxide"):setup({
	update_db = true,
})

require("recycle-bin"):setup()

require("restore"):setup({
	show_confirm = true,
	suppress_success_notification = false,
})
