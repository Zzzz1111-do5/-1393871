--!optimize 2
-- 雪山地图用到的 Sketchfab 模型（都是 CC-BY 4.0，http://creativecommons.org/licenses/by/4.0/）的署名：主菜单「制作人员」里列出来
--   （房子见 SnowMeta、山体见 SnowPeaksMeta 各自的 credit；这里是另外几样）；仓库里的完整署名在 models/snow/credits.txt、models/scenery/credits.txt
return {
  "「Low Poly Winter Tree Pack」99.Miles（https://sketchfab.com/3d-models/low-poly-winter-tree-pack-824b124215fe4e459b895c9a5ff6f5a5），CC-BY 4.0："
    .. "雪山的冬天的树、灌木，地面的积雪和化雪泥地贴图；改动：拆成一棵棵树和灌木、面片做成双面、换成 Roblox 的格、贴图缩到 1024",
  "「Fluffy Cloud」Loïc Norgeot（https://sketchfab.com/3d-models/fluffy-cloud-2c887a28840f47cfae6b5dee0d11b842），CC-BY 4.0："
    .. "雪山上空的体积云；改动：每个方向挑 19 片切片、按片数补不透明度、烘上云顶白云底灰的明暗、贴图缩到 1024",
  "「Night Sky Visible Spectrum Monochromatic」commonfactory（https://sketchfab.com/3d-models/night-sky-visible-spectrum-monochromatic-cfb156f03a7341b8a0a0ba0445ca742d），CC-BY 4.0："
    .. "雪山的夜空；改动：星空贴图切成天空盒的六个面、提亮",
  "「Ganymede (moon)」SebastianSosnowski（https://sketchfab.com/3d-models/ganymede-moon-7021e376ecb04b89b11fcbe017e48e8c），CC-BY 4.0："
    .. "雪山的月亮；改动：球面贴图画成侧光的圆盘",
  "「The Sun」tamminen（https://sketchfab.com/3d-models/the-sun-8f31ed4194e34f91bdacbd85dfc5fb39），CC-BY 4.0：雪山的太阳；改动：照模型的颜色画成带光晕的圆盘",
}
