plugins {
    id("com.android.asset-pack")
}

assetPack {
    packName.set("narration_nt")
    dynamicDelivery {
        deliveryType.set("on-demand")
    }
}
