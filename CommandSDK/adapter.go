// VoltLane links Tesla's unmodified Vehicle Command SDK. A single transaction
// owns one SDK connection. The bridge never receives a Tesla bearer token and
// cannot choose a URL. Swift submits the two steps to Tesla using URLSession.
package main

import (
	"context"
	"crypto/ecdh"
	"errors"
	"github.com/teslamotors/vehicle-command/pkg/connector"
	"github.com/teslamotors/vehicle-command/pkg/protocol"
	universal "github.com/teslamotors/vehicle-command/pkg/protocol/protobuf/universalmessage"
	"github.com/teslamotors/vehicle-command/pkg/vehicle"
	"google.golang.org/protobuf/proto"
	"math"
	"regexp"
	"sync/atomic"
	"time"
	"unicode"
	"unicode/utf8"
)

const (
	invalid   = -1
	pairing   = -2
	rejected  = -3
	uncertain = -4
	expired   = -5
	maxPacket = 100000
)

var validVIN = regexp.MustCompile("^[A-HJ-NPR-Z0-9]{3}[3YSXC][A-HJ-NPR-Z0-9]{13}$")

// All times are vehicle-local wall-clock minutes. -1 denotes a missing
// charge boundary, never midnight. Bit zero denotes Sunday per Tesla's SDK.
type schedule struct {
	id                uint64
	mask, first, last int32
	once, enabled     bool
	name              string
}

func (s *schedule) valid(op string) bool {
	if s == nil || s.id == 0 || s.id > 9007199254740991 {
		return false
	}
	if op == "removePrecondition" || op == "removeChargePlan" {
		return s.mask == 0 && s.first == -1 && s.last == -1 && s.name == "" && !s.enabled && !s.once
	}
	if s.mask < 1 || s.mask > 127 || s.once && s.mask&(s.mask-1) != 0 ||
		!utf8.ValidString(s.name) || len(s.name) > 120 {
		return false
	}
	for _, r := range s.name {
		if unicode.IsControl(r) {
			return false
		}
	}
	valid := func(t int32) bool { return t >= 0 && t < 1440 }
	if op == "addPrecondition" {
		return valid(s.first) && s.last == -1
	}
	return op == "addChargePlan" && (valid(s.first) || s.first == -1) && (valid(s.last) || s.last == -1) && s.first != s.last
}
func temperature(n float64) bool { return n >= 15 && n <= 28 && n*2 == math.Floor(n*2) }

type command struct {
	vin, op         string
	value, lat, lon float64
	passenger       float64
	plan            *schedule
}

func (c command) domain() protocol.Domain {
	switch c.op {
	case "lock", "unlock", "frunk", "trunk", "closeTrunk", "drive":
		return protocol.DomainVCSEC
	default:
		return protocol.DomainInfotainment
	}
}
func supportsKey(vin string) bool {
	if !validVIN.MatchString(vin) {
		return false
	}
	if vin[3] != 'S' && vin[3] != 'X' {
		return true
	}
	switch vin[9] {
	case 'M', 'N', 'P', 'R', 'S', 'T', 'V', 'W', 'X', 'Y':
		return true
	}
	return false
}

func (c command) valid() bool {
	if !supportsKey(c.vin) || math.IsNaN(c.value) || math.IsInf(c.value, 0) {
		return false
	}
	n := c.value
	if c.plan != nil {
		if n != 0 || c.passenger != 0 || !c.plan.valid(c.op) {
			return false
		}
		if c.op == "removePrecondition" || c.op == "removeChargePlan" {
			return c.lat == 0 && c.lon == 0
		}
		return math.Abs(c.lat) <= 90 && math.Abs(c.lon) <= 180 && (c.lat != 0 || c.lon != 0)
	}
	if c.op == "dualTemp" {
		return temperature(n) && temperature(c.passenger)
	}
	if c.passenger != 0 {
		return false
	}
	switch c.op {
	case "scheduleFirmware":
		// Only the two-minute request described in the review sheet.
		return n == 120 && c.lat == 0 && c.lon == 0
	case "lock", "unlock", "frunk", "trunk", "closeTrunk", "drive", "flash", "horn", "vent", "windows", "chargeOpen", "chargeClose", "start", "stop", "heat", "off", "play", "next", "previous":
		return n == 0
	case "sentry", "defrost", "autoLeft", "autoRight", "wheel":
		return n == 0 || n == 1
	case "overheat":
		return n == 0 || n == 1 || n == 2
	case "seatLeft", "seatRight", "rearLeft", "rearCenter", "rearRight", "keeper":
		return n >= 0 && n <= 3 && n == math.Floor(n)
	case "temp":
		return temperature(n)
	case "limit":
		return n >= 50 && n <= 100 && n == math.Floor(n)
	case "amps":
		return n >= 1 && n <= 48 && n == math.Floor(n)
	case "volume":
		return n >= 0 && n <= 100 && n == math.Floor(n)
	case "garage":
		return n == 0 && math.Abs(c.lat) <= 90 && math.Abs(c.lon) <= 180 && (c.lat != 0 || c.lon != 0)
	}
	return false
}
func (c command) run(ctx context.Context, v *vehicle.Vehicle) error {
	n := c.value
	switch c.op {
	case "scheduleFirmware":
		return v.ScheduleSoftwareUpdate(ctx, 120*time.Second)
	case "lock":
		return v.Lock(ctx)
	case "unlock":
		return v.Unlock(ctx)
	case "frunk":
		return v.OpenFrunk(ctx)
	case "trunk":
		return v.OpenTrunk(ctx)
	case "closeTrunk":
		return v.CloseTrunk(ctx)
	case "drive":
		return v.RemoteDrive(ctx)
	case "flash":
		return v.FlashLights(ctx)
	case "horn":
		return v.HonkHorn(ctx)
	case "vent":
		return v.VentWindows(ctx)
	case "windows":
		return v.CloseWindows(ctx)
	case "chargeOpen":
		return v.ChargePortOpen(ctx)
	case "chargeClose":
		return v.ChargePortClose(ctx)
	case "start":
		return v.ChargeStart(ctx)
	case "stop":
		return v.ChargeStop(ctx)
	case "heat":
		return v.ClimateOn(ctx)
	case "off":
		return v.ClimateOff(ctx)
	case "play":
		return v.ToggleMediaPlayback(ctx)
	case "next":
		return v.MediaNextTrack(ctx)
	case "previous":
		return v.MediaPreviousTrack(ctx)
	case "sentry":
		return v.SetSentryMode(ctx, n == 1)
	case "defrost":
		return v.SetPreconditioningMax(ctx, n == 1, true)
	case "wheel":
		return v.SetSteeringWheelHeater(ctx, n == 1)
	case "autoLeft", "autoRight":
		seat := vehicle.SeatFrontLeft
		if c.op == "autoRight" {
			seat = vehicle.SeatFrontRight
		}
		return v.AutoSeatAndClimate(ctx, []vehicle.SeatPosition{seat}, n == 1)
	case "keeper":
		return v.SetClimateKeeperMode(ctx, vehicle.ClimateKeeperMode(n), false)
	case "overheat":
		return v.SetCabinOverheatProtection(ctx, n != 0, n == 2)
	case "seatLeft", "seatRight", "rearLeft", "rearCenter", "rearRight":
		seat := map[string]vehicle.SeatPosition{"seatLeft": vehicle.SeatFrontLeft, "seatRight": vehicle.SeatFrontRight,
			"rearLeft": vehicle.SeatSecondRowLeft, "rearCenter": vehicle.SeatSecondRowCenter, "rearRight": vehicle.SeatSecondRowRight}[c.op]
		return v.SetSeatHeater(ctx, map[vehicle.SeatPosition]vehicle.Level{seat: vehicle.Level(n)})
	case "addPrecondition":
		p := c.plan
		return v.AddPreconditionSchedule(ctx, &vehicle.PreconditionSchedule{Id: p.id, Name: p.name, DaysOfWeek: p.mask, Enabled: p.enabled, OneTime: p.once,
			PreconditionTime: p.first, Latitude: float32(c.lat), Longitude: float32(c.lon)})
	case "removePrecondition":
		return v.RemovePreconditionSchedule(ctx, c.plan.id)
	case "addChargePlan":
		p := c.plan
		plan := &vehicle.ChargeSchedule{Id: p.id, Name: p.name, DaysOfWeek: p.mask, Enabled: p.enabled, OneTime: p.once, Latitude: float32(c.lat), Longitude: float32(c.lon)}
		if p.first >= 0 {
			plan.StartEnabled = true
			plan.StartTime = p.first
		}
		if p.last >= 0 {
			plan.EndEnabled = true
			plan.EndTime = p.last
		}
		return v.AddChargeSchedule(ctx, plan)
	case "removeChargePlan":
		return v.RemoveChargeSchedule(ctx, c.plan.id)
	case "dualTemp":
		return v.ChangeClimateTemp(ctx, float32(n), float32(c.passenger))
	case "temp":
		return v.ChangeClimateTemp(ctx, float32(n), float32(n))
	case "limit":
		return v.ChangeChargeLimit(ctx, int32(n))
	case "amps":
		return v.SetChargingAmps(ctx, int32(n))
	case "volume":
		return v.SetVolume(ctx, float32(n/10))
	case "garage":
		return v.TriggerHomelink(ctx, float32(c.lat), float32(c.lon))
	}
	return errors.New("unknown command")
}

type pipe struct {
	vin                        string
	local                      bool
	ctx                        context.Context
	cancel                     context.CancelFunc
	outbound, incoming         chan []byte
	finished                   chan int
	handshakeSent, commandSent atomic.Bool
	busy                       atomic.Bool
}

func (p *pipe) Receive() <-chan []byte { return p.incoming }
func (p *pipe) VIN() string            { return p.vin }
func (p *pipe) PreferredAuthMethod() connector.AuthMethod {
	if p.local {
		return connector.AuthMethodGCM
	}
	return connector.AuthMethodHMAC
}
func (p *pipe) RetryInterval() time.Duration  { return time.Second * 45 }
func (p *pipe) AllowedLatency() time.Duration { return 10 * time.Second }
func (p *pipe) Close()                        {}
func (p *pipe) Send(ctx context.Context, b []byte) error {
	// Limit this request to a handshake and exactly one signed operation,
	// including the case of an ambiguous response from the car.
	var msg universal.RoutableMessage
	if len(b) == 0 || len(b) > maxPacket || proto.Unmarshal(b, &msg) != nil {
		return errors.New("bad payload")
	}
	if msg.GetSessionInfoRequest() != nil {
		if !p.handshakeSent.CompareAndSwap(false, true) {
			return errors.New("no handshake retry")
		}
	} else {
		if !p.handshakeSent.Load() || msg.GetSignatureData() == nil || len(msg.GetProtobufMessageAsBytes()) == 0 || !p.commandSent.CompareAndSwap(false, true) {
			return errors.New("no unsigned command or replay")
		}
	}
	select {
	case p.outbound <- append([]byte(nil), b...):
		return nil
	case <-ctx.Done():
		return ctx.Err()
	case <-p.ctx.Done():
		return p.ctx.Err()
	}
}
func newPipe(c command, private []byte) *pipe {
	return openPipe(c, private, false)
}
func openPipe(c command, private []byte, local bool) *pipe {
	if local && !c.allowedOnRadio() {
		return nil
	}
	if !c.valid() {
		return nil
	}
	if _, err := ecdh.P256().NewPrivateKey(private); err != nil {
		return nil
	}
	key := protocol.UnmarshalECDHPrivateKey(private)
	if key == nil {
		return nil
	}
	limit := 30 * time.Second
	if local {
		limit = 8 * time.Second
	}
	ctx, cancel := context.WithTimeout(context.Background(), limit)
	p := &pipe{vin: c.vin, local: local, ctx: ctx, cancel: cancel, outbound: make(chan []byte), incoming: make(chan []byte, 4), finished: make(chan int, 1)}
	go func() {
		result := invalid
		defer func() {
			if recover() != nil {
				result = uncertain
			}
			p.finished <- result
		}()
		v, err := vehicle.NewVehicle(p, key, nil)
		if err != nil {
			return
		}
		if err = v.Connect(ctx); err != nil {
			return
		}
		defer v.Disconnect()
		result = pairing
		if err = v.StartSession(ctx, []protocol.Domain{c.domain()}); err != nil {
			return
		}
		result = uncertain
		if err = c.run(ctx, v); err == nil {
			result = 0
		} else if protocol.IsNominalError(err) || !protocol.MayHaveSucceeded(err) {
			result = rejected
		}
	}()
	return p
}
func (p *pipe) next(reply []byte) ([]byte, int) {
	if !p.busy.CompareAndSwap(false, true) {
		return nil, invalid
	}
	defer p.busy.Store(false)
	if len(reply) > maxPacket {
		return nil, invalid
	}
	if len(reply) > 0 {
		select {
		case p.incoming <- reply:
		case <-p.ctx.Done():
			return nil, expired
		case status := <-p.finished:
			return nil, status
		}
	}
	select {
	case b := <-p.outbound:
		return b, len(b)
	case status := <-p.finished:
		return nil, status
	case <-p.ctx.Done():
		return nil, expired
	}
}
