// Offline interoperability test with a freshly generated pair of ephemeral keys.
package main

import (
	"bytes"
	"crypto/ecdh"
	"crypto/rand"
	"github.com/teslamotors/vehicle-command/internal/authentication"
	"github.com/teslamotors/vehicle-command/pkg/protocol"
	car "github.com/teslamotors/vehicle-command/pkg/protocol/protobuf/carserver"
	u "github.com/teslamotors/vehicle-command/pkg/protocol/protobuf/universalmessage"
	vc "github.com/teslamotors/vehicle-command/pkg/protocol/protobuf/vcsec"
	"google.golang.org/protobuf/proto"
	"math"
	"testing"
	"time"
)

const synthetic = "5YJ3E1EA0LF000001"

func TestCarKeys(t *testing.T) {
	for _, code := range "3YSXC" {
		vin := "5YJ" + string(code) + "E1EA0RF000001"
		if !supportsKey(vin) {
			t.Fatalf("expected compatible %c", code)
		}
	}
	for _, vin := range []string{"5YJSE1EA0LF000001", "5YJXE1EA0KF000001", "5YJDE1EA0RF000001", "5YJYE1EA0RF00000I", "/bad"} {
		if supportsKey(vin) {
			t.Fatal("incompatible vehicle allowed")
		}
	}
}

func TestBoundaries(t *testing.T) {
	for _, c := range []command{
		{vin: synthetic, op: "amps", value: 49}, {vin: synthetic, op: "amps", value: -1},
		{vin: synthetic, op: "scheduleFirmware", value: 0}, {vin: synthetic, op: "scheduleFirmware", value: -1},
		{vin: synthetic, op: "scheduleFirmware", value: 121}, {vin: synthetic, op: "scheduleFirmware", value: 120, lat: 1},
		{vin: synthetic, op: "limit", value: 5}, {vin: synthetic, op: "temp", value: 18.2},
		{vin: synthetic, op: "wheel", value: math.NaN()}, {vin: synthetic, op: "seatLeft", value: 4},
		{vin: synthetic, op: "network"}, {vin: synthetic, op: "garage"}, {vin: "/bad", op: "flash"},
	} {
		if c.valid() {
			t.Fatal("invalid job accepted")
		}
	}
	if newPipe(command{vin: synthetic, op: "flash"}, make([]byte, 32)) != nil {
		t.Fatal("accepted zero scalar")
	}
}
func replyTo(m *u.RoutableMessage) *u.RoutableMessage {
	return &u.RoutableMessage{ToDestination: m.GetFromDestination(), FromDestination: m.GetToDestination(), RequestUuid: m.GetUuid(), Uuid: make([]byte, 16)}
}
func encode(t *testing.T, m proto.Message) []byte {
	t.Helper()
	b, err := proto.Marshal(m)
	if err != nil {
		t.Fatal(err)
	}
	return b
}
func packet(t *testing.T, p *pipe, prev []byte) *u.RoutableMessage {
	t.Helper()
	b, n := nextForTest(t, p, prev)
	m := new(u.RoutableMessage)
	if n <= 0 || n != len(b) || proto.Unmarshal(b, m) != nil {
		t.Fatalf("invalid SDK packet, status %d", n)
	}
	return m
}
func nextForTest(t *testing.T, p *pipe, reply []byte) ([]byte, int) {
	t.Helper()
	if !p.local {
		return p.next(reply)
	}
	if len(reply) != 0 && !p.radioInput(reply) {
		t.Fatal("radio input failed")
	}
	end := time.Now().Add(2 * time.Second)
	for time.Now().Before(end) {
		payload, code := p.radioNext()
		switch {
		case code == 0:
			time.Sleep(time.Millisecond)
			continue
		case code == radioOK:
			return nil, 0
		case code < 0:
			return nil, code
		case code == len(payload) && len(reply) == 0:
			return payload, code
		case code == radioIntent+len(payload) && len(reply) > 0:
			return payload, len(payload)
		default:
			t.Fatal("incorrect BLE transaction phase")
		}
	}
	t.Fatal("no radio response")
	return nil, invalid
}
func exchange(t *testing.T, c command, reject bool) {
	runExchange(t, c, reject, false)
}
func runExchange(t *testing.T, c command, reject bool, local bool) {
	t.Helper()
	client, e := ecdh.P256().GenerateKey(rand.Reader)
	if e != nil {
		t.Fatal(e)
	}
	server, e := authentication.NewECDHPrivateKey(rand.Reader)
	if e != nil {
		t.Fatal(e)
	}
	p := openPipe(c, client.Bytes(), local)
	if p == nil {
		t.Fatal("rejected valid job")
	}
	defer p.cancel()
	timer := time.AfterFunc(2500*time.Millisecond, p.cancel)
	defer timer.Stop()
	hello := packet(t, p, nil)
	req := hello.GetSessionInfoRequest()
	if req == nil || !bytes.Equal(req.GetPublicKey(), client.PublicKey().Bytes()) || hello.GetToDestination().GetDomain() != c.domain() {
		t.Fatal("bad hello")
	}
	verifier, err := authentication.NewVerifier(server, []byte(c.vin), c.domain(), req.GetPublicKey())
	if err != nil {
		t.Fatal(err)
	}
	response := replyTo(hello)
	if err = verifier.SetSessionInfo(hello.GetUuid(), response); err != nil {
		t.Fatal(err)
	}
	signed := packet(t, p, encode(t, response))
	if local && signed.GetSignatureData().GetAES_GCM_PersonalizedData() == nil {
		t.Fatal("local action requires GCM")
	}
	if signed.GetToDestination().GetDomain() != c.domain() || signed.GetSignatureData() == nil {
		t.Fatal("wrong signature route")
	}
	identifier := authentication.RequestID(signed)
	plain, err := verifier.Verify(signed)
	if err != nil || len(plain) == 0 {
		t.Fatalf("signature check failed: %v", err)
	}
	ack := replyTo(signed)
	var payload []byte
	if c.domain() == protocol.DomainVCSEC {
		action := new(vc.UnsignedMessage)
		if proto.Unmarshal(plain, action) != nil || action.GetSubMessage() == nil {
			t.Fatal("unknown VCSEC request")
		}
		payload = encode(t, &vc.FromVCSECMessage{SubMessage: &vc.FromVCSECMessage_VehicleStatus{VehicleStatus: &vc.VehicleStatus{}}})
	} else {
		action := new(car.Action)
		if proto.Unmarshal(plain, action) != nil || action.GetVehicleAction() == nil {
			t.Fatal("unknown vehicle request")
		}
		va := action.GetVehicleAction()
		if c.op == "scheduleFirmware" {
			install := va.GetVehicleControlScheduleSoftwareUpdateAction()
			if install == nil || install.GetOffsetSec() != 120 {
				t.Fatal("wrong vehicle update delay")
			}
		}
		if s := c.plan; s != nil {
			switch c.op {
			case "addPrecondition":
				x := va.GetAddPreconditionScheduleAction()
				if x == nil || x.GetId() != s.id || x.GetDaysOfWeek() != s.mask || x.GetPreconditionTime() != s.first || x.GetEnabled() != s.enabled || x.GetOneTime() != s.once || x.GetLatitude() != float32(c.lat) || x.GetLongitude() != float32(c.lon) || x.GetName() != s.name {
					t.Fatal("incorrect departure plan payload")
				}
			case "addChargePlan":
				x := va.GetAddChargeScheduleAction()
				if x == nil || x.GetId() != s.id || x.GetDaysOfWeek() != s.mask || x.GetStartEnabled() != (s.first >= 0) || x.GetEndEnabled() != (s.last >= 0) || x.GetEnabled() != s.enabled || x.GetOneTime() != s.once || x.GetLatitude() != float32(c.lat) || x.GetLongitude() != float32(c.lon) || x.GetName() != s.name ||
					(s.first >= 0 && x.GetStartTime() != s.first) || (s.last >= 0 && x.GetEndTime() != s.last) {
					t.Fatal("incorrect charge timing")
				}
			case "removePrecondition":
				if va.GetRemovePreconditionScheduleAction().GetId() != s.id {
					t.Fatal("wrong departure id")
				}
			case "removeChargePlan":
				if va.GetRemoveChargeScheduleAction().GetId() != s.id {
					t.Fatal("wrong charging id")
				}
			default:
				t.Fatal("unexpected action")
			}
		}
		if c.op == "dualTemp" {
			hvac := va.GetHvacTemperatureAdjustmentAction()
			if hvac == nil || hvac.GetDriverTempCelsius() != float32(c.value) || hvac.GetPassengerTempCelsius() != float32(c.passenger) {
				t.Fatal("temperature zones mixed")
			}
		}
		result := car.OperationStatus_E_OPERATIONSTATUS_OK
		if reject {
			result = car.OperationStatus_E_OPERATIONSTATUS_ERROR
		}
		payload = encode(t, &car.Response{ActionStatus: &car.ActionStatus{Result: result}})
	}
	ack.Payload = &u.RoutableMessage_ProtobufMessageAsBytes{ProtobufMessageAsBytes: payload}
	if err = verifier.Encrypt(ack, identifier, 1); err != nil {
		t.Fatal(err)
	}
	extra, status := nextForTest(t, p, encode(t, ack))
	if len(extra) != 0 || (!reject && status != 0) || (reject && status != rejected) {
		t.Fatalf("incorrect final result %d", status)
	}
	if p.Send(p.ctx, encode(t, signed)) == nil || p.Send(p.ctx, encode(t, hello)) == nil {
		t.Fatal("unexpected repeat")
	}
}
func TestEndToEnd(t *testing.T) {
	t.Run("vehicle-installation", func(t *testing.T) {
		job := command{vin: synthetic, op: "scheduleFirmware", value: 120}
		if job.allowedOnRadio() {
			t.Fatal("OTA must not bypass Fleet review via Bluetooth")
		}
		exchange(t, job, false)
		exchange(t, job, true)
	})
	values := map[string]float64{"keeper": 3, "overheat": 2, "temp": 21.5, "limit": 80, "amps": 16, "volume": 40, "seatRight": 3, "seatLeft": 1, "sentry": 1, "autoRight": 1, "defrost": 1, "wheel": 1}
	for _, op := range []string{"keeper", "overheat", "flash", "lock", "unlock", "frunk", "trunk", "closeTrunk", "drive", "horn", "vent", "windows", "chargeOpen", "chargeClose", "start", "stop", "heat", "off", "play", "next", "previous", "sentry", "defrost", "autoLeft", "autoRight", "wheel", "seatLeft", "seatRight", "temp", "limit", "amps", "volume", "garage"} {
		t.Run(op, func(t *testing.T) {
			exchange(t, command{vin: synthetic, op: op, value: values[op], lat: 1, lon: 1}, false)
		})
	}
	t.Run("denied", func(t *testing.T) { exchange(t, command{vin: synthetic, op: "flash"}, true) })
}

func TestPlansAndZones(t *testing.T) {
	const id = uint64(1788888888)
	wake := schedule{id, 62, 450, -1, false, true, "Früh"}
	for i, p := range []command{
		{vin: synthetic, op: "addPrecondition", lat: 50.05, lon: 8.61, plan: &wake},
		{vin: synthetic, op: "addPrecondition", lat: -34.5, lon: 83.25, plan: &schedule{id, 64, 0, -1, true, false, ""}},
		{vin: synthetic, op: "addChargePlan", lat: 50, lon: 8, plan: &schedule{id, 127, 1320, 360, false, true, "Nacht"}},
		{vin: synthetic, op: "addChargePlan", lat: 50, lon: 8, plan: &schedule{id, 1, -1, 0, true, true, ""}},
		{vin: synthetic, op: "addChargePlan", lat: 50, lon: 8, plan: &schedule{id, 65, 0, -1, false, true, ""}},
		{vin: synthetic, op: "removePrecondition", plan: &schedule{id, 0, -1, -1, false, false, ""}},
		{vin: synthetic, op: "removeChargePlan", plan: &schedule{id, 0, -1, -1, false, false, ""}},
		{vin: synthetic, op: "dualTemp", value: 20.5, passenger: 22},
		{vin: synthetic, op: "rearLeft", value: 1}, {vin: synthetic, op: "rearRight", value: 2}, {vin: synthetic, op: "rearCenter", value: 3},
	} {
		t.Run(p.op, func(t *testing.T) {
			exchange(t, p, false)
			if i == 0 {
				exchange(t, p, true)
			}
		})
	}
	for _, p := range []command{
		{vin: synthetic, op: "addPrecondition"},
		{vin: synthetic, op: "removePrecondition", plan: &wake},
		{vin: synthetic, op: "addPrecondition", lat: math.NaN(), lon: 8, plan: &wake},
		{vin: synthetic, op: "addPrecondition", lat: 49, lon: -181, plan: &wake},
		{vin: synthetic, op: "addPrecondition", plan: &wake},
		{vin: synthetic, op: "addPrecondition", lat: 49, plan: &schedule{id, 1, 1440, -1, false, true, ""}},
		{vin: synthetic, op: "addPrecondition", lat: 49, plan: &schedule{id, 128, 100, -1, false, true, ""}},
		{vin: synthetic, op: "addPrecondition", lat: 49, plan: &schedule{id, 62, 100, -1, true, true, ""}},
		{vin: synthetic, op: "addPrecondition", lat: 49, plan: &schedule{id, 1, 100, -1, false, true, "x\ny"}},
		{vin: synthetic, op: "addChargePlan", lat: 49, plan: &schedule{id, 1, -1, -1, false, true, ""}},
		{vin: synthetic, op: "addChargePlan", lat: 49, plan: &schedule{id, 1, 600, 600, false, true, ""}},
		{vin: synthetic, op: "addChargePlan", lat: 49, plan: &schedule{0, 1, 0, 1, false, true, ""}},
		{vin: synthetic, op: "chargeOpen", lat: 49, plan: &wake},
		{vin: synthetic, op: "dualTemp", passenger: 62, value: 21},
		{vin: synthetic, op: "dualTemp", passenger: 18.25, value: 21},
		{vin: synthetic, op: "rearLeft", value: 4},
	} {
		if p.valid() {
			t.Fatal("unsafe or malformed job", p.op)
		}
	}
}
