plugins {
    id("com.android.asset-pack")
}

assetPack {
    packName.set("narration_ot")
    dynamicDelivery {
        deliveryType.set("install-time")
    }
}
