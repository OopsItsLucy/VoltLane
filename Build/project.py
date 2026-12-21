"""Generate a deterministic, self-contained multi-platform Xcode project."""
from pathlib import Path
from hashlib import sha256
import json
import os

os.chdir(Path(__file__).resolve().parent.parent)
out=Path('VoltLane.xcodeproj')
(out / 'xcshareddata/xcschemes').mkdir(parents=True,exist_ok=True)
objects={}
def key(name):
    return sha256(('sf-app-v1:'+name).encode()).hexdigest()[:24].upper()
def define(ident,kind,**props):
    assert key(ident) not in objects, ident
    objects[key(ident)]={'isa':kind,**props}
    return key(ident)

product=define('product','PBXFileReference',explicitFileType='wrapper.application',includeInIndex=0,path='VoltLane.app',sourceTree='BUILT_PRODUCTS_DIR')
products=define('products','PBXGroup',children=[product],name='Products',sourceTree='<group>')

sources=[]
resources=[]
def file(path,kind,phase=None):
    ref=define('file:'+path,'PBXFileReference',lastKnownFileType=kind,path=path,sourceTree='SOURCE_ROOT')
    if phase is not None:
        phase.append(define('build:'+path,'PBXBuildFile',fileRef=ref))
    return ref
def group(name,children):
    return define('group:'+name,'PBXGroup',children=children,name=name,sourceTree='<group>')
groups=[file('VoltLane/VoltLaneApp.swift','sourcecode.swift',sources)]
ui_test=os.environ.get("VOLTLANE_UI_TEST") == "1"
if ui_test: groups.append(file('Tests/UIFleet.swift','sourcecode.swift',sources))
for name in ['Model','Network','Views','Panels']:
    members=[file(str(p),'sourcecode.swift',sources) for p in sorted(Path('VoltLane',name).glob('*.swift'))]
    groups.append(group(name,members))
groups+=[file('VoltLane/Renderer','folder',resources),file('VoltLane/Assets/Assets.xcassets','folder.assetcatalog',resources)]
catalogs = [file(str(p),'text.json.xcstrings',resources) for p in sorted(Path('VoltLane/Localization').glob('*.xcstrings'))]
if catalogs: groups.append(group('Localization',catalogs))
support=group('Support',[file('Support/Info.plist','text.plist.xml'),file('Support/PrivacyInfo.xcprivacy','text.xml',resources),file('Support/Web/snowflake/return.html','text.html',resources),file('Support/Command','folder'),file('CommandSDK','folder')])
root=define('root','PBXGroup',children=[group('VoltLane',groups),support,group('Development',[file('RenderSource','folder'),file('Build','folder'),file('Tests','folder'),file('Designs','folder')]),products],sourceTree='<group>')
phases=[]
for kind,files in [('Sources',sources),('Frameworks',[]),('Resources',resources)]:
    phases.append(define('buildphase'+kind,'PBX'+kind+'BuildPhase',buildActionMask=2147483647,files=files,runOnlyForDeploymentPostprocessing=0))
base={
 'SDKROOT':'auto','SUPPORTED_PLATFORMS':'iphoneos iphonesimulator macosx','IPHONEOS_DEPLOYMENT_TARGET':'17.0','MACOSX_DEPLOYMENT_TARGET':'14.0',
 'CLANG_ENABLE_MODULES':'YES','CLANG_ENABLE_OBJC_ARC':'YES','GCC_C_LANGUAGE_STANDARD':'gnu17','ENABLE_USER_SCRIPT_SANDBOXING':'YES',
 'SWIFT_VERSION':'5.0','SWIFT_STRICT_CONCURRENCY':'minimal','SWIFT_EMIT_LOC_STRINGS':'NO','CLANG_WARN_DOCUMENTATION_COMMENTS':'YES',
 'ENABLE_STRICT_OBJC_MSGSEND':'YES','GCC_NO_COMMON_BLOCKS':'YES','ALWAYS_SEARCH_USER_PATHS':'NO'
}
targetBase={
 'ARCHS':'arm64','SWIFT_OBJC_BRIDGING_HEADER':'Support/Command/SnowBridge.h',
 'LIBRARY_SEARCH_PATHS':['$(inherited)','"$(SRCROOT)/Support/Command/$(PLATFORM_NAME)"'],
 'OTHER_LDFLAGS':['$(inherited)','-lSnowCommands','-framework','Security','-framework','CoreFoundation','-framework','SystemConfiguration'],
 'PRODUCT_NAME':'$(TARGET_NAME)','PRODUCT_BUNDLE_IDENTIFIER':'org.example.voltlane','CODE_SIGN_STYLE':'Automatic',
 'CODE_SIGN_IDENTITY[sdk=macosx*]':'-','CODE_SIGN_ENTITLEMENTS[sdk=iphone*]':'Support/Status.entitlements','DEVELOPMENT_TEAM':'','GENERATE_INFOPLIST_FILE':'NO','INFOPLIST_FILE':'Support/Info.plist',
 'TARGETED_DEVICE_FAMILY':'1,2','MARKETING_VERSION':'2.0.3','CURRENT_PROJECT_VERSION':'31',
 'SWIFT_VERSION':'5.0','SUPPORTED_PLATFORMS':'iphoneos iphonesimulator macosx','SUPPORTS_MACCATALYST':'NO',
 'SUPPORTS_MAC_DESIGNED_FOR_IPHONE_IPAD':'NO','SUPPORTS_XR_DESIGNED_FOR_IPHONE_IPAD':'NO',
 'ASSETCATALOG_COMPILER_APPICON_NAME':'AppIcon','ASSETCATALOG_COMPILER_GENERATE_SWIFT_ASSET_SYMBOL_EXTENSIONS':'NO',
 'ENABLE_PREVIEWS':'YES','ENABLE_HARDENED_RUNTIME[sdk=macosx*]':'YES',
 'PRINCIPAL_CLASS':'UIApplication','PRINCIPAL_CLASS[sdk=macosx*]':'NSApplication',
 'LD_RUNPATH_SEARCH_PATHS':['$(inherited)','@executable_path/Frameworks'],
 'LD_RUNPATH_SEARCH_PATHS[sdk=macosx*]':['$(inherited)','@executable_path/../Frameworks']
}
def configs(part):
    configs=[]
    for label in ('Debug','Release'):
        settings=dict(base if part=='proj' else widgetBase if part=='widget' else targetBase)
        if part=='proj':
            debug=label=='Debug'
            settings.update({'SWIFT_OPTIMIZATION_LEVEL':'-Onone' if debug else '-O',
                          'DEBUG_INFORMATION_FORMAT':'dwarf' if debug else 'dwarf-with-dsym',
                          'SWIFT_ACTIVE_COMPILATION_CONDITIONS':'DEBUG $(inherited)' if debug else '$(inherited)',
                          'ENABLE_TESTABILITY':'YES' if debug else 'NO','ONLY_ACTIVE_ARCH':'YES' if debug else 'NO',
                          'SWIFT_COMPILATION_MODE':'singlefile' if debug else 'wholemodule'})
        configs.append(define(part+label,'XCBuildConfiguration',buildSettings=settings,name=label))
    return define(part+'settings','XCConfigurationList',buildConfigurations=configs,defaultConfigurationIsVisible=0,defaultConfigurationName='Release')
if ui_test:
    targetBase['PRODUCT_BUNDLE_IDENTIFIER']='org.example.voltlane.garagetests'
    targetBase['SWIFT_ACTIVE_COMPILATION_CONDITIONS']='VOLTLANE_UI_TEST $(inherited)'
widgetBase = {
    'SDKROOT':'iphoneos','ARCHS':'arm64','SWIFT_VERSION':'5.0','IPHONEOS_DEPLOYMENT_TARGET':'17.0',
    'APPLICATION_EXTENSION_API_ONLY':'YES','CODE_SIGN_STYLE':'Automatic','DEVELOPMENT_TEAM':'',
    'GENERATE_INFOPLIST_FILE':'NO','INFOPLIST_FILE':'VoltLaneWidgets/Info.plist',
    'PRODUCT_BUNDLE_IDENTIFIER':targetBase['PRODUCT_BUNDLE_IDENTIFIER']+'.status',
    'PRODUCT_NAME':'VoltLaneWidgets', 'SKIP_INSTALL':'YES','TARGETED_DEVICE_FAMILY':'1,2',
    'MARKETING_VERSION':targetBase['MARKETING_VERSION'],'CURRENT_PROJECT_VERSION':targetBase['CURRENT_PROJECT_VERSION'],
    'SWIFT_ACTIVE_COMPILATION_CONDITIONS':'VOLTLANE_WIDGET $(inherited)',
    'SUPPORTED_PLATFORMS':'iphoneos iphonesimulator','SUPPORTS_MACCATALYST':'NO',
    'LD_RUNPATH_SEARCH_PATHS':['$(inherited)','@executable_path/Frameworks','@executable_path/../../Frameworks']}
projectconfig=configs('proj')
target=define('target','PBXNativeTarget',buildConfigurationList=configs('app'),buildPhases=phases,buildRules=[],dependencies=[],name='VoltLane',productName='VoltLane',productReference=product,productType='com.apple.product-type.application')
# The widget target is an iOS-only dependency. The Mac app stays self-contained.
widgetProduct=define('widgetproduct','PBXFileReference',explicitFileType='wrapper.app-extension',includeInIndex=0,path='VoltLaneWidgets.appex',sourceTree='BUILT_PRODUCTS_DIR')
objects[products]['children'].append(widgetProduct)
widgetSources=[define('widget-shared','PBXBuildFile',fileRef=key('file:VoltLane/Panels/Board.swift'))]
widgetResources=[define('widgetPrivacy','PBXBuildFile',fileRef=key('file:Support/PrivacyInfo.xcprivacy'))]
members=[file('VoltLaneWidgets/Info.plist','text.plist.xml'),file('Support/Status.entitlements','text.plist.entitlements')]
for path in sorted(Path('VoltLaneWidgets').glob('*.swift')):
    ref=file(str(path),'sourcecode.swift',widgetSources)
    members.append(ref)
    if path.name!='Widgets.swift':
        sources.append(define('statusboard-'+path.name,'PBXBuildFile',fileRef=ref,platformFilter='ios'))
members.append(file('VoltLane/Renderer/Poster.png','image.png',widgetResources))
catalog=file('VoltLaneWidgets/Widget.xcstrings','text.json.xcstrings',widgetResources)
members.append(catalog)
resources.append(define('statuscatalog','PBXBuildFile',fileRef=catalog,platformFilter='ios'))
if ui_test:
    if Path('Tests/PanelGallery.swift').is_file(): members.append(file('Tests/PanelGallery.swift','sourcecode.swift',sources))
objects[root]['children'].append(group('VoltLaneWidgets',members))
widgetPhases=[define('widgetphase'+k,'PBX'+k+'BuildPhase',buildActionMask=2147483647,files=fs,runOnlyForDeploymentPostprocessing=0) for k,fs in [('Sources',widgetSources),('Frameworks',[]),('Resources',widgetResources)]]
widget=define('widgettarget','PBXNativeTarget',buildConfigurationList=configs('widget'),buildPhases=widgetPhases,buildRules=[],dependencies=[],name='VoltLaneWidgets',productName='VoltLaneWidgets',productReference=widgetProduct,productType='com.apple.product-type.app-extension')
proxy=define('widgetproxy','PBXContainerItemProxy',containerPortal=key("project"),proxyType=1,remoteGlobalIDString=widget,remoteInfo='VoltLaneWidgets')
dep=define('widgetdep','PBXTargetDependency',target=widget,targetProxy=proxy,platformFilter='ios')
objects[target]['dependencies'].append(dep)
embed=define('embedwidget','PBXBuildFile',fileRef=widgetProduct,platformFilter='ios',settings={'ATTRIBUTES':['RemoveHeadersOnCopy']})
phase=define('embedextension','PBXCopyFilesBuildPhase',buildActionMask=2147483647,dstPath='',dstSubfolderSpec=13,files=[embed],name='Embed Widget Extension',runOnlyForDeploymentPostprocessing=0)
objects[target]['buildPhases'].append(phase)
if ui_test:
    # Scratch simulator-only target for the real hierarchy and controls,
    # isolated from any personal app or provisioning profile.
    uiapp=define('UITests','PBXFileReference',explicitFileType='wrapper.cfbundle',includeInIndex=0,path='SFTaps.xctest',sourceTree='BUILT_PRODUCTS_DIR')
    objects[products]['children'].append(uiapp)
    uisrc=[]
    testfile=file('Tests/AppUITests.swift','sourcecode.swift',uisrc)
    objects[root]['children'].append(testfile)
    testphases=[define('testphase'+k,'PBX'+k+'BuildPhase',buildActionMask=2147483647,files=fs,runOnlyForDeploymentPostprocessing=0) for k,fs in [('Sources',uisrc),('Frameworks',[]),('Resources',[])]]
    testconfigs=[define('tconf'+lab,'XCBuildConfiguration',buildSettings={'SDKROOT':'iphoneos','ARCHS':'arm64','IPHONEOS_DEPLOYMENT_TARGET':'17.0','PRODUCT_BUNDLE_IDENTIFIER':'org.example.voltlane.taps','PRODUCT_NAME':'SFTaps','TEST_TARGET_NAME':'VoltLane','SWIFT_VERSION':'5.0','SUPPORTED_PLATFORMS':'iphoneos iphonesimulator','GENERATE_INFOPLIST_FILE':'YES','TARGETED_DEVICE_FAMILY':'1,2','LD_RUNPATH_SEARCH_PATHS':['$(inherited)','@executable_path/Frameworks','@loader_path/Frameworks']},name=lab) for lab in ['Debug','Release']]
    cf=define('tconfiglist','XCConfigurationList',buildConfigurations=testconfigs,defaultConfigurationIsVisible=0,defaultConfigurationName='Release')
    uiProxy=define('uiproxy','PBXContainerItemProxy',containerPortal=key("project"),proxyType=1,remoteGlobalIDString=target,remoteInfo='VoltLane')
    dep=define('UITdep','PBXTargetDependency',target=target,targetProxy=uiProxy)
    tgt=define('uitarget','PBXNativeTarget',buildConfigurationList=cf,buildPhases=testphases,buildRules=[],dependencies=[dep],name='SFTaps',productName='SFTaps',productReference=uiapp,productType='com.apple.product-type.bundle.ui-testing')
project=define('project','PBXProject',attributes={'BuildIndependentTargetsInParallel':'YES','LastSwiftUpdateCheck':'1600','LastUpgradeCheck':'1600','TargetAttributes':{target:{'CreatedOnToolsVersion':'16.0','ProvisioningStyle':'Automatic'}}},buildConfigurationList=projectconfig,compatibilityVersion='Xcode 14.0',developmentRegion='de',hasScannedForEncodings=0,knownRegions=['de','en','fr','es','it','nl','pt','Base'],mainGroup=root,productRefGroup=products,projectDirPath='',projectRoot='',targets=[target,widget])
objects[project]["attributes"]["TargetAttributes"][widget]={"CreatedOnToolsVersion":"16.0","ProvisioningStyle":"Automatic"}
if ui_test:
    objects[project]["targets"].append(tgt)
    objects[project]["attributes"]["TargetAttributes"][tgt]={"CreatedOnToolsVersion":"16.0","TestTargetID":target}
def string(s):
    if s and all(c.isascii() and (c.isalnum() or c in '._') for c in s):return s
    return json.dumps(s,ensure_ascii=False)
def encode(x,level=0):
    inner='\t'*(level+1)
    if isinstance(x,dict):
        return '{\n'+''.join(inner+string(k)+' = '+encode(v,level+1)+';\n' for k,v in x.items())+'\t'*level+'}'
    if isinstance(x,list):
        return '(\n'+''.join(inner+encode(i,level+1)+',\n' for i in x)+'\t'*level+')'
    if isinstance(x,int):return str(x)
    return string(x)

d={'archiveVersion':1,'classes':{},'objectVersion':56,'objects':objects,'rootObject':project}
(out/'project.pbxproj').write_text('// !$*UTF8*$!\n'+encode(d)+'\n')
testbuild=''
testlist='<Testables/>'
if ui_test:
    testref=f'<BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{tgt}" BuildableName="SFTaps.xctest" BlueprintName="SFTaps" ReferencedContainer="container:VoltLane.xcodeproj"/>'
    testbuild=f'<BuildActionEntry buildForTesting="YES" buildForRunning="NO" buildForProfiling="NO" buildForArchiving="NO" buildForAnalyzing="NO">{testref}</BuildActionEntry>'
    testlist=f'<Testables><TestableReference skipped="NO" parallelizable="NO">{testref}</TestableReference></Testables>'
ref=f'<BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{target}" BuildableName="VoltLane.app" BlueprintName="VoltLane" ReferencedContainer="container:VoltLane.xcodeproj"/>'
(out/'xcshareddata/xcschemes/VoltLane.xcscheme').write_text(f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion="1600" version="1.7">
 <BuildAction parallelizeBuildables="YES" buildImplicitDependencies="YES">
   <BuildActionEntries>
    <BuildActionEntry buildForTesting="YES" buildForRunning="YES" buildForProfiling="YES" buildForArchiving="YES" buildForAnalyzing="YES">
      {ref}
    </BuildActionEntry>
   {testbuild}</BuildActionEntries>
 </BuildAction>
 <TestAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.DebuggerFoundation.Launcher.LLDB" shouldUseLaunchSchemeArgsEnv="YES">
   {testlist}
 </TestAction>
 <LaunchAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.DebuggerFoundation.Launcher.LLDB" launchStyle="0" useCustomWorkingDirectory="NO" ignoresPersistentStateOnLaunch="NO" debugDocumentVersioning="YES" debugServiceExtension="internal" allowLocationSimulation="NO">
   <BuildableProductRunnable runnableDebuggingMode="0">{ref}</BuildableProductRunnable>
 </LaunchAction>
 <ProfileAction buildConfiguration="Release" shouldUseLaunchSchemeArgsEnv="YES" savedToolIdentifier="" useCustomWorkingDirectory="NO" debugDocumentVersioning="YES">
   <BuildableProductRunnable runnableDebuggingMode="0">{ref}</BuildableProductRunnable>
 </ProfileAction>
 <AnalyzeAction buildConfiguration="Debug"/>
 <ArchiveAction buildConfiguration="Release" revealArchiveInOrganizer="YES"/>
</Scheme>
''')
print(f"{len(sources)} Swift source files, {len(resources)} resource entries, {len(objects)} PBX objects")
