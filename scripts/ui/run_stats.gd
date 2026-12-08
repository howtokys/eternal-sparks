extends GridContainer

func show_stats(stats: Dictionary, time_label := "Clear time") -> void:
	var seconds := int(stats.get("seconds", 0))
	var minutes := floori(seconds / 60.0)
	%TimeLabel.text = time_label
	%Time.text = "%d:%02d" % [minutes, seconds % 60]
	%Rooms.text = str(int(stats.get("rooms", 0)))
	%Enemies.text = str(int(stats.get("enemies", 0)))
	%Coins.text = str(int(stats.get("coins", 0)))
