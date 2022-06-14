extends FileDialog


# Declare member variables here. Examples:
# var a = 2
# var b = "text"


# Called when the node enters the scene tree for the first time.
func _ready():
	pass # Replace with function body.


# Called every frame. 'delta' is the elapsed time since the previous frame.
#func _process(delta):
#	pass


func _on_LoadFile_pressed():
	self.popup_centered()
	# undisable it when we enter a name for a file that doesn't already exist
	self.get_ok().disabled = true 
