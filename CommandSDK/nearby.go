// Read-only Bluetooth transport for Tesla's Vehicle Command SDK.
// No Fleet tokens, actuator methods, key enrolment or wake requests.
package main

import (
	"context"
	"crypto/ecdh"
	"errors"
	"sync/atomic"
	"time"

	"github.com/teslamotors/vehicle-command/pkg/connector"
	"github.com/teslamotors/vehicle-command/pkg/protocol"
	u "github.com/teslamotors/vehicle-command/pkg/protocol/protobuf/universalmessage"
	"github.com/teslamotors/vehicle-command/pkg/protocol/protobuf/vcsec"
	"github.com/teslamotors/vehicle-command/pkg/vehicle"
)

const (
	nearbyLimit  = 16384
	eventData    = 65536
	readBad      = -1
	readAsleep   = -2
	readNotReady = -3
	readSession  = -4
	readTimeout  = -5
	readMissing  = -6
	readDenied   = -7
	readUnknown  = -8
	readInactive = -9
	readOversize = -10
	readVerified = -11
	readNoTime   = -12
)

type readKind int

const (
	readBody readKind = iota
	readDrive
	readClimate
	readCharge
	readDoors
	readTires
	readAppearance
	readProof // authenticated challenge only, never a request to add a key
	readMedia
	readSoftware
)

var categories = map[readKind]vehicle.StateCategory{
	readDrive:    vehicle.StateCategoryDrive,
	readClimate:  vehicle.StateCategoryClimate,
	readCharge:   vehicle.StateCategoryCharge,
	readDoors:    vehicle.StateCategoryClosures,
	readTires:    vehicle.StateCategoryTirePressure,
	readMedia:    vehicle.StateCategoryMedia,
	readSoftware: vehicle.StateCategorySoftwareUpdate,
}

type nearbyEvent struct {
	data []byte
	code int
}
type nearbyReader struct {
	key        protocol.ECDHPrivateKey
	vin        string
	ctx        context.Context
	cancel     context.CancelFunc
	messages   chan []byte
	events     chan nearbyEvent
	queries    chan readKind
	busy       atomic.Bool
	session    bool
	awakeUntil time.Time
}

func (n *nearbyReader) VIN() string                               { return n.vin }
func (n *nearbyReader) Receive() <-chan []byte                    { return n.messages }
func (n *nearbyReader) RetryInterval() time.Duration              { return 7 * time.Second }
func (n *nearbyReader) AllowedLatency() time.Duration             { return 4 * time.Second }
func (n *nearbyReader) PreferredAuthMethod() connector.AuthMethod { return connector.AuthMethodGCM }
func (n *nearbyReader) Close()                                    {}
func (n *nearbyReader) Send(ctx context.Context, data []byte) error {
	if len(data) == 0 || len(data) > nearbyLimit || !n.busy.Load() {
		return errors.New("invalid reader packet")
	}
	select {
	case <-n.ctx.Done():
		return n.ctx.Err()
	case <-ctx.Done():
		return ctx.Err()
	case n.events <- nearbyEvent{append([]byte(nil), data...), len(data)}:
		return nil
	}
}
func makeNearby(vin string, raw []byte) *nearbyReader {
	if !supportsKey(vin) || len(raw) != 32 {
		return nil
	}
	if _, err := ecdh.P256().NewPrivateKey(raw); err != nil {
		return nil
	}
	key := protocol.UnmarshalECDHPrivateKey(raw)
	if key == nil {
		return nil
	}
	return openNearby(vin, key)
}
func openNearby(vin string, key protocol.ECDHPrivateKey) *nearbyReader {
	ctx, cancel := context.WithCancel(context.Background())
	n := &nearbyReader{vin: vin, key: key, ctx: ctx, cancel: cancel, messages: make(chan []byte, 16), events: make(chan nearbyEvent, 4), queries: make(chan readKind, 1)}
	v, err := vehicle.NewVehicle(n, key, nil)
	if err != nil {
		cancel()
		return nil
	}
	go n.run(v)
	return n
}
func (n *nearbyReader) run(v *vehicle.Vehicle) {
	defer n.cancel()
	defer func() { _ = recover() }()
	if v.Connect(n.ctx) != nil {
		return
	}
	defer v.Disconnect()
	for {
		select {
		case <-n.ctx.Done():
			return
		case k := <-n.queries:
			response := n.fetch(v, k)
			select {
			case n.events <- response:
			case <-n.ctx.Done():
				return
			}
		}
	}
}
func (n *nearbyReader) start(k readKind) bool {
	if _, ok := categories[k]; !ok && k != readBody && k != readAppearance && k != readProof {
		return false
	}
	if !n.busy.CompareAndSwap(false, true) {
		return false
	}
	select {
	case n.queries <- k:
		return true
	default:
		n.busy.Store(false)
		return false
	}
}

// A radio timeout while negotiating is not a rejection of the vehicle key.
// Keep the normal short radio backoff unless the SDK reports a session error.
func sessionFailure(ctx context.Context, err error) int {
	return readFailure(ctx, err, readSession)
}

// Expose typed reasons only. Do not copy SDK messages, permissions or
// vehicle data into a log or application preferences.
func readFailure(ctx context.Context, err error, fallback int) int {
	if errors.Is(err, context.DeadlineExceeded) || errors.Is(err, context.Canceled) || ctx.Err() != nil {
		return readTimeout
	}
	if errors.Is(err, protocol.ErrKeyNotPaired) {
		return readUnknown
	}
	var fault *protocol.RoutableMessageError
	if errors.As(err, &fault) {
		switch fault.Code {
		case u.MessageFault_E_MESSAGEFAULT_ERROR_INSUFFICIENT_PRIVILEGES:
			return readDenied
		case u.MessageFault_E_MESSAGEFAULT_ERROR_UNKNOWN_KEY_ID:
			return readUnknown
		case u.MessageFault_E_MESSAGEFAULT_ERROR_INACTIVE_KEY:
			return readInactive
		case u.MessageFault_E_MESSAGEFAULT_ERROR_RESPONSE_MTU_EXCEEDED:
			return readOversize
		}
	}
	return fallback
}

func (n *nearbyReader) fetch(v *vehicle.Vehicle, k readKind) nearbyEvent {
	// One query owns the link at a time. A missing optional reply must not
	// stall speed and closure updates for the full initial handshake timeout.
	timeout := 6 * time.Second
	if n.session && k != readProof {
		timeout = 2400 * time.Millisecond
	}
	ctx, cancel := context.WithTimeout(n.ctx, timeout)
	defer cancel()
	fail := func(code int) nearbyEvent { return nearbyEvent{code: code} }
	if k == readBody {
		// This is the SDK's low-power VCSEC information request. It gives
		// a hint about sleep, never an authenticated lock or drive reading.
		n.awakeUntil = time.Time{}
		body, err := v.BodyControllerState(ctx)
		if err != nil || body == nil {
			return fail(readTimeout)
		}
		switch body.GetVehicleSleepStatus() {
		case vcsec.VehicleSleepStatus_E_VEHICLE_SLEEP_STATUS_ASLEEP:
			return fail(readAsleep)
		case vcsec.VehicleSleepStatus_E_VEHICLE_SLEEP_STATUS_AWAKE:
			n.awakeUntil = time.Now().Add(14 * time.Second)
			return observed([]byte("{\"awake\":true}"))
		default:
			return fail(readNotReady)
		}
	}
	category, ok := categories[k]
	if (!ok && k != readAppearance && k != readProof) || !time.Now().Before(n.awakeUntil) {
		return fail(readNotReady)
	}
	if !n.session {
		if err := v.StartSession(ctx, []protocol.Domain{protocol.DomainInfotainment}); err != nil {
			return fail(sessionFailure(ctx, err))
		}
		n.session = true
	}
	if !time.Now().Before(n.awakeUntil) {
		return fail(readNotReady)
	}
	if k == readProof {
		return nearbyEvent{code: readVerified}
	}
	if k == readAppearance {
		return observed(readDesignState(ctx, v))
	}
	state, err := v.GetState(ctx, category)
	if err != nil {
		return fail(readFailure(ctx, err, readMissing))
	}
	if state != nil && missingMeasurementTime(k, state) {
		return fail(readNoTime)
	}
	return observed(project(k, state))
}
func observed(data []byte) nearbyEvent {
	if len(data) == 0 || len(data) > nearbyLimit {
		return nearbyEvent{code: readMissing}
	}
	return nearbyEvent{data, eventData + len(data)}
}
func (n *nearbyReader) input(data []byte) bool {
	if len(data) == 0 || len(data) > nearbyLimit || n.ctx.Err() != nil {
		return false
	}
	select {
	case n.messages <- data:
		return true
	default:
		return false
	}
}
func (n *nearbyReader) take() nearbyEvent {
	select {
	case e := <-n.events:
		if e.code < 0 || e.code >= eventData {
			n.busy.Store(false)
		}
		return e
	case <-n.ctx.Done():
		return nearbyEvent{code: readBad}
	default:
		return nearbyEvent{}
	}
}
