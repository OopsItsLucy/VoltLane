// Only generated keys and a synthetic vehicle. This test has no radio or network.
package main

import (
	"bytes"
	"context"
	"crypto/ecdh"
	"crypto/rand"
	"encoding/json"
	"errors"
	"testing"
	"time"

	"github.com/teslamotors/vehicle-command/internal/authentication"
	"github.com/teslamotors/vehicle-command/pkg/protocol"
	car "github.com/teslamotors/vehicle-command/pkg/protocol/protobuf/carserver"
	u "github.com/teslamotors/vehicle-command/pkg/protocol/protobuf/universalmessage"
	vc "github.com/teslamotors/vehicle-command/pkg/protocol/protobuf/vcsec"
	"google.golang.org/protobuf/encoding/protojson"
	"google.golang.org/protobuf/encoding/protowire"
	"google.golang.org/protobuf/proto"
	"google.golang.org/protobuf/types/known/timestamppb"
)

func event(t *testing.T, r *nearbyReader) nearbyEvent {
	t.Helper()
	limit := time.Now().Add(4 * time.Second)
	for time.Now().Before(limit) {
		if item := r.take(); item.code != 0 {
			return item
		}
		time.Sleep(time.Millisecond)
	}
	t.Fatal("reader did not produce an event")
	return nearbyEvent{}
}
func outgoing(t *testing.T, r *nearbyReader) *u.RoutableMessage {
	t.Helper()
	e := event(t, r)
	m := new(u.RoutableMessage)
	if e.code <= 0 || e.code >= eventData || len(e.data) != e.code || proto.Unmarshal(e.data, m) != nil {
		t.Fatalf("expected SDK packet, got %d", e.code)
	}
	return m
}
func bodyStatus(t *testing.T, r *nearbyReader, awake vc.VehicleSleepStatus_E) int {
	t.Helper()
	if !r.start(readBody) || r.start(readClimate) {
		t.Fatal("overlapping BLE read")
	}
	m := outgoing(t, r)
	b := new(vc.UnsignedMessage)
	if m.GetToDestination().GetDomain() != protocol.DomainVCSEC || proto.Unmarshal(m.GetProtobufMessageAsBytes(), b) != nil ||
		b.GetInformationRequest() == nil || b.GetInformationRequest().GetInformationRequestType() != vc.InformationRequestType_INFORMATION_REQUEST_TYPE_GET_STATUS {
		t.Fatal("not a read-only status check")
	}
	resp := replyTo(m)
	payload := encode(t, &vc.FromVCSECMessage{SubMessage: &vc.FromVCSECMessage_VehicleStatus{VehicleStatus: &vc.VehicleStatus{VehicleSleepStatus: awake}}})
	resp.Payload = &u.RoutableMessage_ProtobufMessageAsBytes{ProtobufMessageAsBytes: payload}
	if !r.input(encode(t, resp)) {
		t.Fatal("body response dropped")
	}
	return event(t, r).code
}
func TestRadioSessionFailure(t *testing.T) {
	ctx := context.Background()
	refused := errors.New("key not accepted by fixture")
	if sessionFailure(ctx, refused) != readSession || sessionFailure(ctx, context.DeadlineExceeded) != readTimeout {
		t.Fatal("radio timeout confused with rejected vehicle key")
	}
	abandoned, cancel := context.WithCancel(ctx)
	cancel()
	if sessionFailure(abandoned, refused) != readTimeout {
		t.Fatal("disconnected session should be retried")
	}
}

func TestLocalReader(t *testing.T) {
	client, err := ecdh.P256().GenerateKey(rand.Reader)
	if err != nil {
		t.Fatal(err)
	}
	if makeNearby("invalid", client.Bytes()) != nil || makeNearby(synthetic, make([]byte, 32)) != nil {
		t.Fatal("invalid configuration")
	}
	r := makeNearby(synthetic, client.Bytes())
	if r == nil {
		t.Fatal("reader")
	}
	defer r.cancel()
	if r.start(77) || r.start(-1) || r.input(make([]byte, nearbyLimit+1)) || r.input(nil) {
		t.Fatal("unsafe request")
	}
	if !r.start(readDrive) || event(t, r).code != readNotReady {
		t.Fatal("read without awake state")
	}
	if bodyStatus(t, r, vc.VehicleSleepStatus_E_VEHICLE_SLEEP_STATUS_ASLEEP) != readAsleep {
		t.Fatal("sleep not recognized")
	}
	if !r.start(readClimate) || event(t, r).code != readNotReady {
		t.Fatal("must not contact sleeping infotainment")
	}
	if !r.start(readAppearance) || event(t, r).code != readNotReady {
		t.Fatal("no styling request while asleep")
	}
	if bodyStatus(t, r, vc.VehicleSleepStatus_E_VEHICLE_SLEEP_STATUS_UNKNOWN) != readNotReady {
		t.Fatal("unknown must not start")
	}
	if bodyStatus(t, r, vc.VehicleSleepStatus_E_VEHICLE_SLEEP_STATUS_AWAKE) < eventData {
		t.Fatal("not awake")
	}
	server, err := authentication.NewECDHPrivateKey(rand.Reader)
	if err != nil {
		t.Fatal(err)
	}
	var verifier *authentication.Verifier
	tests := []struct {
		k     readKind
		raw   string
		field string
		want  any
	}{
		{readDrive, "{\"drive_state\":{\"shift_state\":{\"D\":{}},\"speed\":16,\"speed_float\":16.5,\"active_route_destination\":\"NOT FOR DISPLAY\",\"timestamp\":\"2026-12-16T08:13:59Z\"}}", "speed", 16.5},
		{readClimate, "{\"climate_state\":{\"is_climate_on\":false,\"inside_temp_celsius\":19.5,\"driver_temp_setting\":20,\"climate_keeper_mode\":{\"Party\":{}},\"timestamp\":\"2026-12-16T08:14:00Z\"}}", "climate_keeper_mode", "camp"},
		{readCharge, "{\"charge_state\":{\"battery_level\":73,\"charger_power\":11,\"charging_state\":{\"Charging\":{}},\"timestamp\":\"2026-12-16T08:14:01Z\"}}", "charging_state", "Charging"},
		{readDoors, "{\"closures_state\":{\"locked\":true,\"door_open_driver_front\":false,\"sentry_mode_state\":{\"Armed\":{}},\"timestamp\":\"2026-12-16T08:14:02Z\"}}", "df", false},
		{readAppearance, "{}", "wheel_type", "UberTurbine20Gunpowder"},
		{readTires, "{\"tire_pressure_state\":{\"tpms_pressure_fl\":2.75,\"timestamp\":\"2026-12-16T08:14:03Z\"}}", "tpms_pressure_fl", 2.75},
	}
	for i, tc := range tests {
		if i == 1 {
			// Drop a tyre reply on the established session, then serve a
			// different authenticated category without recreating the reader.
			if !r.start(readTires) {
				t.Fatal("tyre request")
			}
			lost := outgoing(t, r)
			if _, err := verifier.Verify(lost); err != nil {
				t.Fatal(err)
			}
			if event(t, r).code != readTimeout {
				t.Fatal("missing timeout event")
			}
			late := replyTo(lost)
			if err := verifier.Encrypt(late, authentication.RequestID(lost), 1); err != nil {
				t.Fatal(err)
			}
			if !r.input(encode(t, late)) {
				t.Fatal("late packet")
			}
		}
		if !r.start(tc.k) {
			t.Fatal("cannot read")
		}
		if i == 0 {
			hello := outgoing(t, r)
			if !bytes.Equal(hello.GetSessionInfoRequest().GetPublicKey(), client.PublicKey().Bytes()) {
				t.Fatal("hello")
			}
			verifier, err = authentication.NewVerifier(server, []byte(synthetic), protocol.DomainInfotainment, client.PublicKey().Bytes())
			if err != nil {
				t.Fatal(err)
			}
			response := replyTo(hello)
			if err = verifier.SetSessionInfo(hello.GetUuid(), response); err != nil {
				t.Fatal(err)
			}
			r.input(encode(t, response))
		}
		m := outgoing(t, r)
		if m.GetToDestination().GetDomain() != protocol.DomainInfotainment || m.GetSignatureData() == nil {
			t.Fatal("unsigned read")
		}
		identifier := authentication.RequestID(m)
		plain, err := verifier.Verify(m)
		if err != nil {
			t.Fatal(err)
		}
		act := new(car.Action)
		if proto.Unmarshal(plain, act) != nil || act.GetVehicleAction().GetGetVehicleData() == nil {
			t.Fatal("only GetVehicleData is allowed")
		}
		sample := new(car.VehicleData)
		if err = protojson.Unmarshal([]byte(tc.raw), sample); err != nil {
			t.Fatal(err)
		}
		if tc.k == readAppearance {
			if !bytes.Equal(plain, designRequest()) || !bytes.Equal(encode(t, act.GetVehicleAction().GetGetVehicleData()), []byte{0x32, 0}) {
				t.Fatal("only the fixed GetVehicleConfig read")
			}
			blob := designPart(9, designPart(52, nil))
			blob = append(blob, designPart(13, designPart(9, nil))...)
			blob = append(blob, designPart(11, designPart(2, nil))...)
			blob = append(blob, designPart(28, designPart(5, nil))...)
			blob = append(blob, designPart(35, designPart(4, nil))...)
			blob = append(blob, designPart(27, encode(t, timestamppb.New(time.Now())))...)
			blob = append(blob, designPart(146, []byte("#1357AC"))...)
			blob = append(blob, designPart(179, []byte("NOT FOR DISPLAY"))...)
			blob = protowire.AppendVarint(protowire.AppendTag(blob, 200, protowire.VarintType), 0)
			sample.ProtoReflect().SetUnknown(designPart(7, blob))
		}
		resp := replyTo(m)
		payload := encode(t, &car.Response{ActionStatus: &car.ActionStatus{}, ResponseMsg: &car.Response_VehicleData{VehicleData: sample}})
		resp.Payload = &u.RoutableMessage_ProtobufMessageAsBytes{ProtobufMessageAsBytes: payload}
		if err = verifier.Encrypt(resp, identifier, 1); err != nil {
			t.Fatal(err)
		}
		if !r.input(encode(t, resp)) {
			t.Fatal("response not delivered")
		}
		e := event(t, r)
		var row map[string]map[string]any
		if e.code <= eventData || json.Unmarshal(e.data, &row) != nil || len(row) != 1 || bytes.Contains(e.data, []byte("NOT FOR DISPLAY")) {
			t.Fatalf("bad or unfiltered response (%d) category %d", e.code, i)
		}
		for _, fields := range row {
			if fields[tc.field] != tc.want || fields["timestamp"] == nil {
				t.Fatalf("invalid category %d field %s", i, tc.field)
			}
			if tc.k == readAppearance && (fields["exterior_color"] != "PearlWhite" || fields["spoiler_type"] != "Passive" || fields["paint_color_override"] != "#1357AC" || fields["interior_trim_type"] != "White" || fields["exterior_trim_type"] != "SatinBlack" || fields["wheel_caps_on"] != false || len(fields) != 8) {
				t.Fatal("unfiltered configuration")
			}
			if i == 1 && fields["is_climate_on"] != false {
				t.Fatal("explicit off must survive")
			}
			if i == 0 && fields["shift_state"] != "D" {
				t.Fatal("lost gear")
			}
		}
	}
	if bodyStatus(t, r, vc.VehicleSleepStatus_E_VEHICLE_SLEEP_STATUS_ASLEEP) != readAsleep {
		t.Fatal("sleep after data")
	}
	if !r.start(readDrive) || event(t, r).code != readNotReady {
		t.Fatal("read continued after sleep")
	}
	if project(readClimate, &car.VehicleData{}) != nil || project(readDoors, nil) != nil {
		t.Fatal("missing data cannot become defaults")
	}
}

func designPart(n protowire.Number, b []byte) []byte {
	return protowire.AppendBytes(protowire.AppendTag(nil, n, protowire.BytesType), b)
}
func TestAppearanceProjection(t *testing.T) {
	if projectDesign(nil) != nil || projectDesign(new(car.VehicleData)) != nil {
		t.Fatal("empty config")
	}
	f := func(b []byte) []byte {
		sample := new(car.VehicleData)
		sample.ProtoReflect().SetUnknown(b)
		return projectDesign(sample)
	}
	valid := designPart(7, designPart(9, designPart(5, nil)))
	field := designPart(9, designPart(5, nil))
	capOn := protowire.AppendVarint(protowire.AppendTag(nil, 200, protowire.VarintType), 1)
	for _, invalid := range [][]byte{
		designPart(7, designPart(200, []byte{0})), designPart(7, append(capOn, capOn...)),
		designPart(7, append(field, field...)), designPart(7, protowire.AppendVarint(protowire.AppendTag(nil, 200, protowire.VarintType), 2)),
		nil, {0x3a, 0xff}, designPart(7, []byte{255}), designPart(7, designPart(9, designPart(999, nil))),
		designPart(7, designPart(146, []byte("private text"))), designPart(7, designPart(11, []byte{255})),
		designPart(7, designPart(13, designPart(1, []byte("other")))), append(valid, valid...), append(valid, 0x04),
	} {
		if f(invalid) != nil {
			t.Fatal("must discard incomplete or unsupported options")
		}
	}
	if !bytes.Contains(f(valid), []byte("Pinwheel18")) || bytes.Contains(f(valid), []byte("timestamp")) {
		t.Fatal("no invented dates")
	}
}
