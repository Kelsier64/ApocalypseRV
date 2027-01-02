extends RefCounted
class_name Coop
## What the rest of the game asks about co-op. Solo play has no session, so every answer is the plain one.
## docs/plans/coop.md has the design: the host runs the world, everyone else shows replicas of it.

## Untyped on purpose. Items load this file, and the session knows every item: a typed link would load them in a circle.
static var session: Node

static func active() -> bool: return is_instance_valid(session)
static func hosting() -> bool: return is_instance_valid(session) and session.is_host
## True when this machine only shows the world. Nothing here may change it: ask the host instead.
static func guest() -> bool: return is_instance_valid(session) and not session.is_host

## Runs node.method(args) where the world is: here, or on the host for a guest.
## The method must be listed in the node's NET_CALLS. Returns true when the call ran here.
static func ask(node: Node, method: StringName, args: Array = []) -> bool:
	if not guest():
		node.callv(method, args)
		return true
	session.state.ask(node, method, args)
	return false

## Host only: runs node.method(args) on every guest that has the node. For one-off sights and sounds.
static func tell(node: Node, method: StringName, args: Array = []) -> void:
	if hosting(): session.state.tell(node, method, args)

## Host only: the same, for the machine of one player. Does nothing for the host's own player.
static func tell_owner(player: Node, method: StringName, args: Array = []) -> void:
	if hosting(): session.state.tell_owner(player, method, args)
