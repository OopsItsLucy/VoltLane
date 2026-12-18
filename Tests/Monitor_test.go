package main

import (
	"bytes"
	"context"
	"crypto/ecdh"
	"crypto/rand"
	"fmt"
	"testing"

	"github.com/teslamotors/vehicle-command/internal/authentication"
	"github.com/teslamotors/vehicle-command/pkg/protocol"
	car "github.com/teslamotors/vehicle-command/pkg/protocol/protobuf/carserver"
	keys "github.com/teslamotors/vehicle-command/pkg/protocol/protobuf/keys"
	u "github.com/teslamotors/vehicle-command/pkg/protocol/protobuf/universalmessage"
	vc "github.com/teslamotors/vehicle-command/pkg/protocol/protobuf/vcsec"
	"google.golang.org/protobuf/encoding/protojson"
	"google.golang.org/protobuf/proto"
)

func TestPublicMonitorOffer(t *testing.T) {
	k, err := ecdh.P256().GenerateKey(rand.Reader)
	if err != nil {
		t.Fatal(err)
	}
	for _, invalid := range [][]byte{nil, k.Bytes(), make([]byte, 65), append(k.PublicKey().Bytes(), 0)} {
		if monitorOffer(invalid) != nil {
			t.Fatal("accepted invalid key")
		}
	}
	raw := monitorOffer(k.PublicKey().Bytes())
	if len(raw) > offerLimit || bytes.Contains(raw, k.Bytes()) {
		t.Fatal("invalid offer")
	}
	var outer vc.ToVCSECMessage
	var inner vc.UnsignedMessage
	if proto.Unmarshal(raw, &outer) != nil || outer.GetSignedMessage().GetSignatureType() != vc.SignatureType_SIGNATURE_TYPE_PRESENT_KEY ||
		proto.Unmarshal(outer.GetSignedMessage().GetProtobufMessageAsBytes(), &inner) != nil {
		t.Fatal("card required")
	}
	op := inner.GetWhitelistOperation()
	add := op.GetAddKeyToWhitelistAndAddPermissions()
	if add.GetKeyRole() != keys.Role_ROLE_VEHICLE_MONITOR || int32(add.GetKeyRole()) != 5 ||
		!bytes.Equal(add.GetKey().GetPublicKeyRaw(), k.PublicKey().Bytes()) ||
		op.GetMetadataForKey().GetKeyFormFactor() != vc.KeyFormFactor_KEY_FORM_FACTOR_IOS_DEVICE {
		t.Fatal("unexpected permissions")
	}
	if !bytes.Equal(raw, monitorOffer(k.PublicKey().Bytes())) {
		t.Fatal("different key on retry")
	}
	for code, want := range map[int]int{0: 0, 3: 1, 4: 1, 5: 3, 13: 0, 24: 3, 25: 2, 26: 2, 28: 3} {
		issue := &vc.WhitelistOperationStatus{WhitelistOperationInformation: vc.WhitelistOperationInformation_E(code)}
		msg := &vc.FromVCSECMessage{SubMessage: &vc.FromVCSECMessage_CommandStatus{CommandStatus: &vc.CommandStatus{
			SubMessage: &vc.CommandStatus_WhitelistOperationStatus{WhitelistOperationStatus: issue},
		}}}
		if got := monitorIssue(encode(t, msg)); got != want {
			t.Fatalf("status %d classified as %d", code, got)
		}
	}
	if monitorIssue(raw) != 0 || monitorIssue([]byte{0xff}) != 0 {
		t.Fatal("invalid acknowledgement")
	}
}

func TestDriverOfferAndActions(t *testing.T) {
	k, err := ecdh.P256().GenerateKey(rand.Reader)
	if err != nil {
		t.Fatal(err)
	}
	raw := driverOffer(k.PublicKey().Bytes())
	var outer vc.ToVCSECMessage
	var inner vc.UnsignedMessage
	if proto.Unmarshal(raw, &outer) != nil || outer.GetSignedMessage().GetSignatureType() != vc.SignatureType_SIGNATURE_TYPE_PRESENT_KEY ||
		proto.Unmarshal(outer.GetSignedMessage().GetProtobufMessageAsBytes(), &inner) != nil {
		t.Fatal("driver approval requires physical card")
	}
	if inner.GetWhitelistOperation().GetAddKeyToWhitelistAndAddPermissions().GetKeyRole() != keys.Role_ROLE_DRIVER ||
		bytes.Contains(raw, k.Bytes()) || bytes.Equal(raw, monitorOffer(k.PublicKey().Bytes())) ||
		cardOffer(k.PublicKey().Bytes(), keys.Role_ROLE_OWNER) != nil {
		t.Fatal("wrong role")
	}
	for _, op := range []string{"drive", "garage", "wake", "closeTrunk", "addPrecondition", "addChargePlan", "unknown"} {
		if openPipe(command{vin: synthetic, op: op}, k.Bytes(), true) != nil {
			t.Fatal("forbidden radio operation")
		}
	}
	values := map[string]float64{"temp": 21.5, "limit": 75, "amps": 12, "volume": 40, "keeper": 2, "overheat": 1, "wheel": 1, "defrost": 1, "autoRight": 1, "seatLeft": 2, "rearCenter": 1}
	for _, op := range []string{"lock", "unlock", "frunk", "trunk", "vent", "windows", "chargeOpen", "chargeClose", "flash", "horn", "start", "stop", "heat", "off", "temp", "defrost", "sentry", "seatLeft", "seatRight", "rearLeft", "rearCenter", "rearRight", "autoLeft", "autoRight", "wheel", "keeper", "overheat", "limit", "amps", "play", "next", "previous", "volume"} {
		t.Run(op, func(t *testing.T) { runExchange(t, command{vin: synthetic, op: op, value: values[op]}, false, true) })
	}
	runExchange(t, command{vin: synthetic, op: "dualTemp", value: 20.5, passenger: 23}, false, true)
	runExchange(t, command{vin: synthetic, op: "heat"}, true, true)
}

func TestExtraRadioGroups(t *testing.T) {
	for _, item := range []struct {
		kind     readKind
		fixture  string
		expected string
	}{
		{readClimate, "{\"climate_state\":{\"timestamp\":\"2026-12-16T08:13:59Z\",\"cabin_overheat_protection\":2}}", "\"cabin_overheat_protection\":\"fan\""},
		{readMedia, "{\"media_state\":{\"timestamp\":\"2026-12-16T08:13:59Z\",\"media_playback_status\":1,\"audio_volume\":4.5,\"audio_volume_max\":10.0}}", "\"audio_playback_status\":\"playing\""},
		{readSoftware, "{\"software_update_state\":{\"timestamp\":\"2026-12-16T08:13:59Z\",\"status\":{\"DownloadingWifiWait\":{}},\"version\":\"2026.40.8\"}}", "\"status\":\"downloading_wifi_wait\""},
		{readSoftware, "{\"software_update_state\":{\"timestamp\":\"2026-12-16T08:13:59Z\",\"status\":{\"Installing\":{}},\"install_perc\":23}}", "\"install_perc\":23"},
	} {
		data := new(car.VehicleData)
		if err := protojson.Unmarshal([]byte(item.fixture), data); err != nil {
			t.Fatal(err)
		}
		if !bytes.Contains(project(item.kind, data), []byte(item.expected)) {
			t.Fatal("missing approved field")
		}
	}
}

func TestMonitorRefusal(t *testing.T) {
	ctx := context.Background()
	for code, want := range map[u.MessageFault_E]int{
		u.MessageFault_E_MESSAGEFAULT_ERROR_INSUFFICIENT_PRIVILEGES: readDenied,
		u.MessageFault_E_MESSAGEFAULT_ERROR_UNKNOWN_KEY_ID:          readUnknown,
		u.MessageFault_E_MESSAGEFAULT_ERROR_INACTIVE_KEY:            readInactive,
		u.MessageFault_E_MESSAGEFAULT_ERROR_RESPONSE_MTU_EXCEEDED:   readOversize,
		u.MessageFault_E_MESSAGEFAULT_ERROR_INVALID_COMMAND:         readMissing,
	} {
		err := fmt.Errorf("SDK: %w", &protocol.RoutableMessageError{Code: code})
		if got := readFailure(ctx, err, readMissing); got != want {
			t.Fatalf("fault %d returned %d", code, got)
		}
	}
	if sessionFailure(ctx, protocol.ErrKeyNotPaired) != readUnknown {
		t.Fatal("missing key")
	}
	if !missingMeasurementTime(readDrive, &car.VehicleData{DriveState: &car.DriveState{}}) {
		t.Fatal("no clock")
	}
}

func TestMonitorProofOnly(t *testing.T) {
	client, err := ecdh.P256().GenerateKey(rand.Reader)
	if err != nil {
		t.Fatal(err)
	}
	r := makeNearby(synthetic, client.Bytes())
	defer r.cancel()
	if !r.start(readProof) || event(t, r).code != readNotReady {
		t.Fatal("no proof before awake")
	}
	if bodyStatus(t, r, vc.VehicleSleepStatus_E_VEHICLE_SLEEP_STATUS_ASLEEP) != readAsleep ||
		!r.start(readProof) || event(t, r).code != readNotReady {
		t.Fatal("sleep gate")
	}
	if bodyStatus(t, r, vc.VehicleSleepStatus_E_VEHICLE_SLEEP_STATUS_AWAKE) < eventData || !r.start(readProof) {
		t.Fatal("awake")
	}
	hello := outgoing(t, r)
	if !bytes.Equal(hello.GetSessionInfoRequest().GetPublicKey(), client.PublicKey().Bytes()) {
		t.Fatal("expected challenge")
	}
	server, err := authentication.NewECDHPrivateKey(rand.Reader)
	if err != nil {
		t.Fatal(err)
	}
	v, err := authentication.NewVerifier(server, []byte(synthetic), protocol.DomainInfotainment, client.PublicKey().Bytes())
	if err != nil {
		t.Fatal(err)
	}
	resp := replyTo(hello)
	if err = v.SetSessionInfo(hello.GetUuid(), resp); err != nil {
		t.Fatal(err)
	}
	if !r.input(encode(t, resp)) || event(t, r).code != readVerified || r.take().code != 0 {
		t.Fatal("proof should stop after challenge")
	}
}
