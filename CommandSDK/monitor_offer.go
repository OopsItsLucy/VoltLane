// This encoder is deliberately separate from nearbyReader. It has no BLE
// transport, Fleet credentials, signing key, VIN or arbitrary role selector.
package main

import (
	"bytes"
	"context"
	"crypto/ecdh"
	"errors"
	"time"

	"github.com/teslamotors/vehicle-command/pkg/connector"
	"github.com/teslamotors/vehicle-command/pkg/protocol/protobuf/keys"
	vc "github.com/teslamotors/vehicle-command/pkg/protocol/protobuf/vcsec"
	"github.com/teslamotors/vehicle-command/pkg/vehicle"
	"google.golang.org/protobuf/proto"
)

const offerLimit = 256

// Only consume the SDK's single, unsigned PRESENT_KEY envelope in memory.
// The car requires physical confirmation. Installing a key through an
// existing credential, changing its role and removing keys are unsupported.
type offerBuffer struct{ packet []byte }

func (b *offerBuffer) VIN() string                               { return "" }
func (b *offerBuffer) Receive() <-chan []byte                    { return nil }
func (b *offerBuffer) Close()                                    {}
func (b *offerBuffer) PreferredAuthMethod() connector.AuthMethod { return connector.AuthMethodGCM }
func (b *offerBuffer) AllowedLatency() time.Duration             { return time.Second }
func (b *offerBuffer) RetryInterval() time.Duration              { return time.Second }
func (b *offerBuffer) Send(_ context.Context, data []byte) error {
	if b.packet != nil || len(data) == 0 || len(data) > offerLimit {
		return errors.New("invalid pairing request")
	}
	b.packet = bytes.Clone(data)
	return nil
}

func monitorOffer(public []byte) []byte {
	return cardOffer(public, keys.Role_ROLE_VEHICLE_MONITOR)
}

func driverOffer(public []byte) []byte {
	return cardOffer(public, keys.Role_ROLE_DRIVER)
}

func cardOffer(public []byte, role keys.Role) []byte {
	if role != keys.Role_ROLE_DRIVER && role != keys.Role_ROLE_VEHICLE_MONITOR {
		return nil
	}
	key, err := ecdh.P256().NewPublicKey(public)
	if err != nil {
		return nil
	}
	b := new(offerBuffer)
	v, err := vehicle.NewVehicle(b, nil, nil)
	if err != nil {
		return nil
	}
	if v.SendAddKeyRequestWithRole(context.Background(), key, role, vc.KeyFormFactor_KEY_FORM_FACTOR_IOS_DEVICE) != nil {
		return nil
	}
	// Fail closed if a newer SDK changes the envelope.
	outer, inner := new(vc.ToVCSECMessage), new(vc.UnsignedMessage)
	if proto.Unmarshal(b.packet, outer) != nil ||
		outer.GetSignedMessage().GetSignatureType() != vc.SignatureType_SIGNATURE_TYPE_PRESENT_KEY ||
		proto.Unmarshal(outer.GetSignedMessage().GetProtobufMessageAsBytes(), inner) != nil {
		return nil
	}
	op := inner.GetWhitelistOperation()
	add := op.GetAddKeyToWhitelistAndAddPermissions()
	if add.GetKeyRole() != role ||
		op.GetMetadataForKey().GetKeyFormFactor() != vc.KeyFormFactor_KEY_FORM_FACTOR_IOS_DEVICE ||
		!bytes.Equal(add.GetKey().GetPublicKeyRaw(), public) {
		return nil
	}
	return b.packet
}

// Untrusted VCSEC indications can report a problem, never a successful
// pairing. Only authenticated, fresh vehicle data can prove the latter.
func monitorIssue(frame []byte) int {
	var msg vc.FromVCSECMessage
	if len(frame) == 0 || len(frame) > 1024 || proto.Unmarshal(frame, &msg) != nil {
		return 0
	}
	code := msg.GetCommandStatus().GetWhitelistOperationStatus().GetWhitelistOperationInformation()
	switch code {
	case vc.WhitelistOperationInformation_E_WHITELISTOPERATION_INFORMATION_NONE,
		vc.WhitelistOperationInformation_E_WHITELISTOPERATION_INFORMATION_ATTEMPTING_TO_ADD_KEY_THAT_IS_ALREADY_ON_THE_WHITELIST:
		return 0
	case vc.WhitelistOperationInformation_E_WHITELISTOPERATION_INFORMATION_KEYFOB_SLOTS_FULL,
		vc.WhitelistOperationInformation_E_WHITELISTOPERATION_INFORMATION_WHITELIST_FULL:
		return 1
	case vc.WhitelistOperationInformation_E_WHITELISTOPERATION_INFORMATION_LOCAL_ENTITY_AUTH_FAILED_TIMED_OUT_WAITING_FOR_TAP,
		vc.WhitelistOperationInformation_E_WHITELISTOPERATION_INFORMATION_LOCAL_ENTITY_AUTH_FAILED_TIMED_OUT_WAITING_FOR_UI_ACK:
		return 2
	default:
		return 3
	}
}
