// cargo run --release --manifest-path tools/x2b/Cargo.toml -- 进.rbxlx 出.rbxl
use std::{fs::File, io::{BufReader, BufWriter}, time::Instant};
fn main() {
    let a: Vec<String> = std::env::args().collect();
    let t = Instant::now();
    let opt = rbx_xml::DecodeOptions::new().property_behavior(rbx_xml::DecodePropertyBehavior::ReadUnknown);
    let dom = rbx_xml::from_reader(BufReader::new(File::open(&a[1]).expect("打不开")), opt).expect("读不懂 rbxlx");
    let n = dom.descendants().count();
    let kids = dom.root().children().to_vec();
    rbx_binary::Serializer::new().compression_type(rbx_binary::CompressionType::Zstd).serialize(BufWriter::new(File::create(&a[2]).expect("写不了")), &dom, &kids).expect("写不成 rbxl");
    let back = rbx_binary::from_reader(BufReader::new(File::open(&a[2]).unwrap())).expect("写出来的读不回来");
    assert_eq!(back.descendants().count(), n, "读回来的东西数目不对");
    println!("{} 个东西，{:.1} MB → {:.1} MB，{:.1} 秒", n, std::fs::metadata(&a[1]).unwrap().len() as f64 / 1e6, std::fs::metadata(&a[2]).unwrap().len() as f64 / 1e6, t.elapsed().as_secs_f32());
}
