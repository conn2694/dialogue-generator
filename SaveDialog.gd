extends FileDialog


# Declare member variables here. Examples:
# var a = 2
# var b = "text"


# Called when the node enters the scene tree for the first time.
func _ready():
	self.current_path = dir_contents(GLOBALS.DIA_PATH)
	self.current_dir = self.current_path 
	get_node("../Container/Label3").text = self.current_dir



# Called every frame. 'delta' is the elapsed time since the previous frame.
#func _process(delta):
#	pass


func _on_LoadFile_pressed():
	self.popup_centered()
	# undisable it when we enter a name for a file that doesn't already exist
	self.get_ok().disabled = true 


# Get the absolute directory of our dialog folder
func dir_contents(path):
	var dir = Directory.new()
	if dir.open(path) == OK:
		return dir.get_current_dir()
	else:
		print("No Dialogue directory found")





func _on_ChangeFileLocation_pressed():
	self.popup_centered()
	# undisable it when we enter a name for a file that doesn't already exist
	self.get_ok().disabled = true 
	self.rect_size = Vector2(300, 300)
