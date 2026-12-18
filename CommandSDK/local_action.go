// A direct control is a separate, one-use exchange. Its transport has no
// access to bearer tokens, server URLs, or the background reading session.
package main

import (
	u "github.com/teslamotors/vehicle-command/pkg/protocol/protobuf/universalmessage"
	"google.golang.org/protobuf/proto"
)

func (c command) allowedOnRadio() bool {
	if c.plan != nil || c.lat != 0 || c.lon != 0 || !c.valid() {
		return false
	}
	switch c.op {
	case "lock", "unlock", "frunk", "trunk", "vent", "windows", "chargeOpen", "chargeClose",
		"flash", "horn", "start", "stop", "heat", "off", "temp", "dualTemp", "defrost", "sentry",
		"seatLeft", "seatRight", "rearLeft", "rearCenter", "rearRight", "autoLeft", "autoRight",
		"wheel", "keeper", "overheat", "limit", "amps", "play", "next", "previous", "volume":
		return true
	default:
		return false
	}
}

const (
	radioOK     = 65536
	radioIntent = 131072
)

func (p *pipe) radioInput(reply []byte) bool {
	if !p.local || len(reply) == 0 || len(reply) > nearbyLimit || p.ctx.Err() != nil {
		return false
	}
	select {
	case p.incoming <- reply:
		return true
	default:
		return false
	}
}

// Nonblocking. A distinct event marks the point of no return. A client
// receiving a signed body must never fall back once it starts that write.
func (p *pipe) radioNext() ([]byte, int) {
	if !p.local || !p.busy.CompareAndSwap(false, true) {
		return nil, invalid
	}
	defer p.busy.Store(false)
	select {
	case packet := <-p.outbound:
		var m u.RoutableMessage
		if len(packet) == 0 || len(packet) > nearbyLimit || proto.Unmarshal(packet, &m) != nil {
			return nil, invalid
		}
		if m.GetSessionInfoRequest() != nil {
			return packet, len(packet)
		}
		if m.GetSignatureData().GetAES_GCM_PersonalizedData() == nil || len(m.GetProtobufMessageAsBytes()) == 0 {
			return nil, invalid
		}
		return packet, radioIntent + len(packet)
	case result := <-p.finished:
		if result == 0 && p.commandSent.Load() {
			return nil, radioOK
		}
		if result >= 0 {
			return nil, invalid
		}
		return nil, result
	case <-p.ctx.Done():
		return nil, expired
	default:
		return nil, 0
	}
}
